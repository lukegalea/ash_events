# SPDX-FileCopyrightText: 2023 ash_events contributors <https://github.com/ash-project/ash_events/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshEvents.Events.Seeder do
  @moduledoc """
  Declares a machine-only bulk seed path on a resource whose writes bypass the
  event log.

  Derived-from-code data — a privilege catalogue diffed at every boot, a lookup
  table regenerated on deploy — is written by machines, on schedule, in bulk.
  Recording every one of those writes in the event log taxes exactly the path
  that cannot opt out of it: each row pays its own `BEGIN`/`COMMIT`, its own
  event INSERT, and the chain triggers' statements, multiplying a seed by
  three-plus statements per row.

  The `seeder` section generates one bulk-upsert create action and registers it
  in `ignore_actions` for you, so the two halves of the contract cannot drift:

  ```
  seeder do
    upsert_identity :unique_key
    upsert_fields [:label]
  end
  ```

  which compiles to:

  ```
  create :seed do
    upsert? true
    upsert_identity :unique_key
    upsert_fields [:label]
  end

  events do
    ignore_actions [:seed] # merged with anything you declared yourself
  end
  ```

  Run it with `AshEvents.Events.Seeder.bulk!/3`, which fills in what
  `Ash.bulk_create!` would otherwise make you hand-pick (the inputs-first
  argument order, the `:domain`, and error-carrying defaults):

  ```
  AshEvents.Events.Seeder.bulk!(inputs, MyResource, actor: actor)
  ```

  The seed path is for machine-only writes. A person's create still goes
  through an audited action; `AshEvents.Events.Seeder.event_free?/1` lets a
  test pin that the seed path writes no events. `upsert_fields` is required —
  bulk upserts refuse to run without it.
  """

  @seeder %Spark.Dsl.Section{
    name: :seeder,
    examples: [
      """
      seeder do
        upsert_identity :unique_privilege
        upsert_fields [:name, :can_be_basic, :can_be_local, :can_be_deep, :can_be_global]
      end
      """,
      """
      seeder do
        action :seed_catalogue
        upsert_identity :unique_key
        upsert_fields [:label, :position]
        accept [:key, :label, :position]
        changes [{Ash.Resource.Change.SetAttribute, [attribute: :archived_at, value: nil]}]
      end
      """
    ],
    schema: [
      action: [
        type: :atom,
        default: :seed,
        doc:
          "The name of the generated bulk-upsert create action. It is added to this resource's `ignore_actions` automatically."
      ],
      upsert_identity: [
        type: :atom,
        required: true,
        doc:
          "The identity the bulk upsert conflicts on. The identity itself must be declared on the resource."
      ],
      upsert_fields: [
        type: {:list, :atom},
        required: true,
        doc:
          "The fields updated when the upsert conflicts. Bulk upserts refuse to run without `upsert_fields`."
      ],
      accept: [
        type: {:list, :atom},
        default: [],
        doc:
          "The action's accepted attributes. Left empty, the resource's `default_accept` is used."
      ],
      changes: [
        type: {:list, {:spark_behaviour, Ash.Resource.Change, Ash.Resource.Change.Builtins}},
        default: [],
        doc:
          "Changes added to the generated action, e.g. clearing an archived-at flag so a re-seed un-archives."
      ],
      description: [
        type: :string,
        default: "Machine-only bulk seed; not recorded in the event log.",
        doc: "The generated action's description."
      ]
    ]
  }

  use Spark.Dsl.Extension, sections: [@seeder]

  @doc false
  def section do
    @seeder
  end

  @doc """
  Runs the resource's generated seed action over `inputs` as one bulk upsert.

  Fills in what `Ash.bulk_create!` needs hand-picked: the inputs-first argument
  order, the `:domain` (from the resource when the resource declares one),
  `return_errors?: true` and `stop_on_error?: true` so a rejected row raises
  naming itself. Additional `opts` are passed through to `Ash.bulk_create!`
  (`actor`, `tenant`, `authorize?`, …).
  """
  def bulk!(inputs, resource, opts \\ []) do
    action = action_name!(resource)

    opts =
      opts
      |> Keyword.put_new(:domain, Ash.Resource.Info.domain(resource))
      |> Keyword.merge(return_errors?: true, stop_on_error?: true)

    Ash.bulk_create!(inputs, resource, action, opts)
  end

  @doc """
  True when the resource's seed action is registered outside the event log.
  """
  def event_free?(resource) do
    action = action_name!(resource)
    action in AshEvents.Events.Info.events_ignore_actions!(resource)
  end

  defp action_name!(resource) do
    AshEvents.Events.Info.seeder_action!(resource)
  end
end
