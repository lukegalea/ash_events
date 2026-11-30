# SPDX-FileCopyrightText: 2023 ash_events contributors <https://github.com/ash-project/ash_events/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshEvents.Events.Transformers.AddSeedActions do
  @moduledoc """
  Builds the bulk-upsert create action a `seeder` section declares and adds the
  action to the resource's `ignore_actions`, before `WrapActions` runs.
  """
  use Spark.Dsl.Transformer

  alias Spark.Dsl.Transformer

  # A normal (non-after) transformer: it must run before WrapActions reads
  # `ignore_actions`.
  def after?(_), do: false

  # sobelow_skip ["DOS.BinToAtom"]
  def transform(dsl) do
    case Transformer.get_option(dsl, [:seeder], :upsert_identity) do
      nil ->
        # No `seeder` section: nothing to build.
        {:ok, dsl}

      identity ->
        name = Transformer.get_option(dsl, [:seeder], :action) || :seed

        opts =
          [
            upsert?: true,
            upsert_identity: identity,
            upsert_fields: Transformer.get_option(dsl, [:seeder], :upsert_fields)
          ]
          |> maybe_put(:accept, non_empty(Transformer.get_option(dsl, [:seeder], :accept)))
          |> maybe_put(
            :description,
            non_empty(Transformer.get_option(dsl, [:seeder], :description))
          )

        changes =
          dsl
          |> Transformer.get_option([:seeder], :changes, [])
          |> case do
            [] -> []
            changes -> Enum.map(changes, &Ash.Resource.Builder.build_action_change/1)
          end

        case Ash.Resource.Builder.build_action(
               :create,
               name,
               Keyword.put(opts, :changes, changes)
             ) do
          {:ok, action} ->
            with {:ok, dsl} <-
                   state(Transformer.add_entity(dsl, [:actions], action, type: :append)),
                 {:ok, dsl} <- state(ignore_action(dsl, name)) do
              {:ok, dsl}
            else
              other ->
                {:error, "AddSeedActions: adding action or ignore failed: #{inspect(other)}"}
            end

          {:error, error} ->
            {:error, "AddSeedActions: building the seed action failed: #{inspect(error)}"}

          other ->
            {:error, "AddSeedActions: unexpected build_action result: #{inspect(other)}"}
        end
    end
  end

  # Spark 2.7.9's add_entity/set_option return the bare dsl state; accept both shapes.
  defp state({:ok, dsl}) when is_map(dsl), do: {:ok, dsl}
  defp state(dsl) when is_map(dsl), do: {:ok, dsl}
  defp state(other), do: other

  defp ignore_action(dsl, name) do
    ignored = Transformer.get_option(dsl, [:events], :ignore_actions) || []

    if name in ignored do
      {:ok, dsl}
    else
      {:ok, Transformer.set_option(dsl, [:events], :ignore_actions, ignored ++ [name])}
    end
  end

  defp maybe_put(opts, _key, nil), do: opts
  defp maybe_put(opts, _key, []), do: opts
  defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)

  defp non_empty(list) when list in [nil, []], do: nil
  defp non_empty(list), do: list
end
