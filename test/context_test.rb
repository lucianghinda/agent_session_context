# frozen_string_literal: true

require "test_helper"
require_relative "support/claude_fixtures"
require_relative "support/fake_summarizer"

class ContextTest < Minitest::Test
  include ClaudeFixtures

  API = Agent::SessionContext

  def test_usage_counts_each_claude_response_once_even_across_a_tool_result
    response = assistant_parts([{ type: "tool_use", id: "c", name: "Read", input: {} }])
    response[:message].merge!(id: "response", usage: { input_tokens: 10 })
    result = user_parts([{ type: "tool_result", tool_use_id: "c", content: "body" }])
    tail = assistant_turn("done")
    tail[:message].merge!(id: "response", usage: { input_tokens: 10 })
    with_session([user_turn("test"), response, result, tail]) do |reader|
      assert_equal 10, API.open(reader.session).turns.first.usage.input
    end
  end

  def test_builtin_summarizer_configuration_is_local_to_the_copy
    with_session([user_turn("test")]) do |reader|
      context = API.open(reader.session)
      selected = []
      backend = FakeSummarizer.new do
        JSON.generate(goals: [], decisions: [], terms: [], constraints: [], open_questions: [], next_actions: [])
      end
      factory = lambda do |name, timeout_seconds:|
        selected << [name, timeout_seconds]
        backend
      end
      API::Summarizers.stub(:for, factory) do
        configured = context.with_summarizer(:codex, timeout: 45)
        assert_empty selected
        configured.summarize
        context.summarize(timeout: 10)
        configured.summarize(using: :claude, timeout: 15)
        configured.summarize
      end
      assert_equal [[:codex, 45], [:claude, 10], [:claude, 15], [:codex, 45]], selected
    end
  end

  def test_codex_keeps_interruptions_separate_from_the_inferred_ending
    with_home do |home, env|
      fixture = File.read(File.join(__dir__, "fixtures/codex/rollout.jsonl"))
      event = { type: "event_msg", timestamp: "2026-08-27T10:05:07Z",
                payload: { type: "turn_aborted", reason: "interrupted", turn_id: "opaque", raw: "secret" } }
      write("#{fixture.chomp}\n#{JSON.generate(event)}\n", home, ".codex", "sessions", "2026", "08", "27",
            "rollout-2026-08-27T10-05-00-00000000-0000-4000-8000-000000000001.jsonl")
      context = API.open(:current, agent: :codex, env:)
      assert_equal 1, context.stats.interruption_count
      assert_predicate context.interruptions.first, :user_stop?
      assert_equal "opaque", context.interruptions.first.turn_id
      assert_equal 5, context.stats.elapsed_seconds
      assert_equal({ unknown: 1 }, context.stats.outcomes)
      assert_equal context.prompts, context.turns.map(&:prompt)
      assert_equal context.interruptions, context.turns.last.interruptions
      assert_equal context.loop.ending, context.handoff.ending
      refute_includes context.handoff.inspect, "secret"
      assert_equal ["README.md"], context.turns.last.files.map(&:label)
    end
  end

  def test_failed_edit_and_retry_are_distinct_across_views
    records = [true, false].each_with_index.flat_map do |error, index|
      [user_turn("fix"),
       assistant_parts([{ type: "tool_use", id: index.to_s, name: "Edit", input: { path: "lib/cart.rb" } }]),
       user_parts([{ type: "tool_result", tool_use_id: index.to_s, is_error: error, content: "private result" }])]
    end
    with_session(records) do |reader|
      context = API.open(reader.session)
      assert_equal(%i[error ok], context.snapshot.tool_activity.map { |item| item.attributes[:outcome] })
      assert_equal(%i[error ok], context.turns.map { |turn| turn.tool_calls.first.outcome })
      assert_equal([[2], [5]], context.turns.map { |turn| turn.files.first.source_refs.map(&:message_index) })
      assert_equal ["0"], context.handoff.failed_calls.map(&:call_id)
      assert_equal({ error: 1, ok: 1 }, context.stats.outcomes)
      refute_includes context.handoff.inspect, "private result"
      backend = FakeSummarizer.new do
        JSON.generate(goals: [], decisions: [], terms: [], constraints: [], open_questions: [], next_actions: [])
      end
      context.summarize(summarizer: backend)
      packet = backend.requests.first.prompt
      refute_includes packet, "private result"
      requests = packet.lines.grep(/"kind":"tool_use"/)
      assert_includes requests.first, '"outcome":"error"'
      assert_includes requests.last, '"outcome":"ok"'
    end
  end

  def test_selection_and_parity
    with_home do |home, env|
      write_transcript(home, [user_turn("test"), assistant_turn("done")])
      env["CLAUDE_CODE_SESSION_ID"] = SESSION
      session = API.current(env:)
      assert_instance_of Agent::Sessions::Session, session

      [API.open(session), API.open(:current, agent: :claude, env:),
       API.open(session.uid, env:), API.open(SESSION, agent: :claude, env:)].each do |context|
        assert_instance_of API::Context, context
        assert_equal session.uid, context.session.uid
        assert_equal API.prompts(session), context.prompts
        assert_equal context.snapshot.prompts, context.prompts
        assert_equal API.loop(session).ending, context.loop.ending
      end
      assert_raises(API::SessionNotFound) { API.open("claude:missing", env:) }
    end
  end

  def test_one_capture_and_explicit_refresh
    with_session([user_turn("first")]) do |reader|
      context = API.open(reader.session)
      assert_equal ["first"], context.prompts.map(&:text)
      File.open(reader.session.path, "a") { |file| file.puts JSON.generate(user_turn("second")) }
      assert_equal 1, context.snapshot.message_count
      assert_equal 1, context.loop.round_trips.size
      assert_equal 1, context.turns.size
      assert_equal 1, context.stats.prompt_count
      assert_equal context.prompts.last.source_refs, context.handoff.last_prompt_refs
      fresh = context.refresh
      assert_equal context.session.uid, fresh.session.uid
      assert_equal %w[first second], fresh.prompts.map(&:text)
      assert_equal 1, context.prompts.size
    end
  end

  def test_local_handoff_omits_bodies_and_injected_text_stays_opt_in
    records = [user_turn("hidden").merge(isMeta: true), user_turn("private prompt"),
               assistant_parts([{ type: "tool_use", id: "c", name: "Read", input: { path: "README.md" } }])]
    with_session(records) do |reader|
      context = API.open(reader.session)
      assert_equal "hidden", context.snapshot(include_injected: true).injected_context.first.text
      assert_nil context.snapshot.injected_context.first.text
      assert_equal ["README.md"], context.handoff.files.map(&:label)
      assert_equal ["c"], context.handoff.unanswered_calls.map(&:call_id)
      assert_equal :stopped_in_the_loop, context.handoff.ending
      refute_includes context.handoff.inspect, "private prompt"
      refute_includes context.inspect, "private prompt"
      assert_equal 1, context.stats.tool_call_count
      assert_nil context.interruptions
      assert_nil context.stats.interruption_count
    end
  end

  def test_empty_session
    with_session([]) do |reader|
      File.write(reader.session.path, "")
      context = API.open(reader.session)
      assert_empty context.turns
      assert_empty context.handoff.last_prompt_refs
      assert_nil context.stats.elapsed_seconds
      assert_equal :empty, context.loop.ending
    end
  end

  def test_configured_copies_share_the_capture_and_keep_settings_separate
    with_session([user_turn("first")]) do |reader|
      context = API.open(reader.session)
      prompts = []
      backend = lambda do |prompt:, schema:|
        prompts << prompt
        JSON.generate(goals: [], decisions: [], terms: [], constraints: [], open_questions: [], next_actions: [])
      end
      configured = context.with_summarizer(backend)
      context.snapshot
      File.open(reader.session.path, "a") { |file| file.puts JSON.generate(user_turn("second")) }
      assert_empty prompts
      assert_instance_of API::Snapshot, configured.summarize
      refute_includes prompts.last, "second"
      configured.refresh.summarize
      assert_includes prompts.last, "second"
      assert_raises(ArgumentError) { configured.summarize(timeout: 20) }
      assert_raises(ArgumentError) { context.with_summarizer(backend, timeout: 20) }
      assert_raises(API::UnsupportedAgent) { context.with_summarizer(:other).summarize }
    end
  end
end
