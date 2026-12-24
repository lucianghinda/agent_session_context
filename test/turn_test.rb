# frozen_string_literal: true

require "test_helper"

class TurnTest < Minitest::Test
  Turn = Agent::SessionContext::Turn
  Prompt = Agent::SessionContext::Prompt
  SourceRef = Agent::SessionContext::SourceRef

  def test_grouped_messages_and_missing_timestamps
    first = prompt(1, 1).with(at: Time.utc(2026, 1, 1))
    second = prompt(2, 5)
    trips = [trip(1), trip(2, messages: 3), trip(3), trip(4)]
    event = Agent::SessionContext::Interruption.new(Time.utc(2026, 1, 2), "interrupted", "a")
    turns = Turn.for(prompts: [first, second], files: [], loop: loop_with(trips, [call(4)]), interruptions: [event])
    assert_equal [trips.first(2), trips.last(2)], turns.map(&:round_trips)
    assert_empty turns.first.tool_calls
    assert_equal [4], turns.last.tool_calls.map(&:asked_in)
    assert_empty turns.flat_map(&:interruptions)
  end

  def test_groups_round_trips_and_calls_by_the_prompt_interval
    first = prompt(1, 2)
    second = prompt(2, 6)
    trips = [trip(1), trip(2), trip(3), trip(4), trip(5), trip(6), trip(7)]
    calls = [call(1), call(3), call(5, answered_in: 7), call(7)]

    turns = Turn.for(prompts: [first, second], files: [], loop: loop_with(trips, calls), interruptions: nil)

    assert turns.frozen?
    assert_equal [first, second], turns.map(&:prompt)
    assert_equal([[2, 3, 4, 5], [6, 7]], turns.map { |turn| turn.round_trips.map(&:index) })
    assert_equal [3, 5], turns.first.tool_calls.map(&:asked_in)
    assert_equal [7], turns.last.tool_calls.map(&:asked_in)
    assert_equal 7, turns.first.tool_calls.last.answered_in
  end

  def test_leaves_activity_before_the_first_prompt_out_of_prompt_led_turns
    turns = Turn.for(prompts: [prompt(1, 3)], files: [], loop: loop_with([trip(1), trip(2), trip(3)], [call(1)]),
                     interruptions: [])

    assert_equal [prompt(1, 3)], turns.map(&:prompt)
    assert_equal [3], turns.first.round_trips.map(&:index)
    assert_empty turns.first.tool_calls
  end

  def test_associates_files_only_when_their_source_ref_matches_a_turn_tool_call
    file_ref = SourceRef.new(session_uid: "s", message_index: 3, part_index: 1)
    other_ref = SourceRef.new(session_uid: "s", message_index: 8, part_index: 1)
    file = Agent::SessionContext::Item.new(kind: :file, label: "a.rb", evidence: :observed, source_refs: [file_ref])
    unrelated = Agent::SessionContext::Item.new(kind: :file, label: "b.rb", evidence: :observed,
                                                source_refs: [other_ref])

    turns = Turn.for(prompts: [prompt(1, 2), prompt(2, 4)], files: [file, unrelated],
                     loop: loop_with([trip(1, messages: 2), trip(2, messages: 2)], [call(2)]),
                     interruptions: nil)

    assert_equal [file], turns.first.files
  end

  def test_interruptions_are_attached_by_unambiguous_time_interval_not_opaque_turn_id
    first = prompt(1, 1).with(at: Time.utc(2026, 1, 1, 10))
    second = prompt(2, 2).with(at: Time.utc(2026, 1, 1, 11))
    interruption = Struct.new(:at, :reason, :turn_id).new(Time.utc(2026, 1, 1, 11, 30), "user stopped", "opaque-id")
    turns = Turn.for(prompts: [first, second], files: [],
                     loop: loop_with([trip(1), trip(2)], []), interruptions: [interruption])

    assert_empty turns.first.interruptions
    assert_equal [interruption], turns.last.interruptions
  end

  private

  def prompt(index, message_index)
    Prompt.new(index: index, at: nil, text: "prompt #{index}",
               source_refs: [SourceRef.new(session_uid: "s", message_index: message_index, part_index: 1)])
  end

  def trip(index, usage: nil, messages: 1)
    Struct.new(:index, :usage, :messages).new(index, usage, Array.new(messages) { Object.new })
  end

  def call(asked_in, answered_in: nil)
    Struct.new(:asked_in, :answered_in).new(asked_in, answered_in)
  end

  def loop_with(trips, calls)
    Struct.new(:round_trips, :tool_calls).new(trips, calls)
  end
end
