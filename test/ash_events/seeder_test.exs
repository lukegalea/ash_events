# SPDX-FileCopyrightText: 2023 ash_events contributors <https://github.com/ash-project/ash_events/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshEvents.SeederTest do
  use AshEvents.RepoCase, async: false

  alias AshEvents.EventLogs.EventLog
  alias AshEvents.Test.SeededWidget

  require Ash.Query

  @inputs [
    %{key: "alpha", label: "first"},
    %{key: "beta", label: "second"}
  ]

  test "the seeder section generates an ignored bulk upsert action" do
    action = Ash.Resource.Info.action(SeededWidget, :seed)

    assert action
    assert action.upsert?
    assert action.upsert_identity == :unique_key
    assert action.upsert_fields == [:label]
    assert :seed in AshEvents.Events.Info.events_ignore_actions!(SeededWidget)
    assert AshEvents.Events.Seeder.event_free?(SeededWidget)
  end

  test "bulk! upserts rows and writes no event-log entries" do
    AshEvents.Events.Seeder.bulk!(SeededWidget, @inputs, authorize?: false)

    AshEvents.Events.Seeder.bulk!(SeededWidget, [%{key: "alpha", label: "re-seeded"}],
      authorize?: false
    )

    rows =
      SeededWidget
      |> Ash.Query.sort(:key)
      |> Ash.read!(authorize?: false)

    assert [%{key: "alpha", label: "re-seeded"}, %{key: "beta", label: "second"}] = rows

    assert [] =
             EventLog
             |> Ash.Query.filter(resource == ^SeededWidget)
             |> Ash.read!(authorize?: false)
  end

  test "event_free? is false without a seeder section" do
    refute AshEvents.Events.Seeder.event_free?(AshEvents.Accounts.User)
  end
end
