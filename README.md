# Agent Session Context

[![Build](https://github.com/lucianghinda/agent_session_context/actions/workflows/main.yml/badge.svg)](https://github.com/lucianghinda/agent_session_context/actions/workflows/main.yml)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.2-red.svg)](https://www.ruby-lang.org/)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.txt)

Inspect and summarize recorded Claude Code and Codex sessions.

## Installation

Use Ruby 3.2 or newer.

Add this line to your application's **Gemfile**:

```ruby
gem "agent_session_context"
```

Then run:

```bash
bundle install
```

## Quick Start

Show the latest recorded session:

```bash
agent-session-context show --current
```

## Usage

### Basic Usage

Show an exact session:

```bash
agent-session-context show codex:SESSION_ID
```

Disambiguate a bare identifier:

```bash
agent-session-context show SESSION_ID --agent codex
```

List exact user prompts:

```bash
agent-session-context prompts --current
```

Render prompts as JSON Lines:

```bash
agent-session-context prompts --current --format jsonl
```

### Current Sessions

Use these variables for `--current`, in order:

1. `AGENT_SESSION_ID` with `AGENT_NAME`
2. `CLAUDE_CODE_SESSION_ID`
3. `CODEX_SESSION_ID`
4. `CODEX_THREAD_ID`

Without variables, let the command select the unique newest session metadata.

Pass `--agent` to restrict that disk search.

Keep present identifiers authoritative.

Never trigger fallback after validating a present identifier.

Clear conflicting Claude and Codex identifiers before retrying.

Expect missing targets, empty stores, and timestamp ties to fail.

Read the selected UID from the CLI warning.

Treat disk selection as recency, not live context.

### Local Context

Include deduplicated injected text explicitly:

```bash
agent-session-context show --current --include-injected
```

Review exact prompts and injected text before sharing them.

Expect `show` to exclude assistant messages, thinking, tool-result bodies, and raw envelopes.

Use `show` and `prompts` without starting a model.

### Agent Loop

Show a session as the agent loop:

```bash
agent-session-context loop --current
```

Print prompts, model entries, tool calls paired with their results, and the last recorded state.

The entry count includes prompts and tool results. Where the store provides no response grouping
(including Codex), each message is a separate entry; neither total entries nor model entries
is a proven count of API requests. JSON retains the `round_trips` field and its `recorded` flags.

Print byte sizes and tool names only, never prompt or tool-result bodies.

The ending is inferred from the last normalized entry; a session may resume after the snapshot.
Codex commentary and reasoning tails are `incomplete`, while a `final_answer` message is
`answered`. Legacy assistant messages without a phase retain the existing inference.

`agent_session_context` requires `agent_sessions` 0.5.0 or later within the 0.x series.
Codex token accounting is handled by `agent_sessions` and adds no conversation
entries or unknown-record warnings. Human CLI diagnostics appear once on stderr; standalone
Ruby views and JSON retain their warnings.

Expect deterministic output: render the same session the same way regardless of machine or time zone.

Render `loop` as text, Markdown, JSON, or JSON Lines with `--format`.

### Summaries

Create a grounded summary:

```bash
agent-session-context summarize --current
```

Choose a backend and timeout:

```bash
agent-session-context summarize --current --using codex --timeout 45
```

Codex summarization was tested successfully against a live recorded session.

Expect summaries to cite recorded source references.

Expect summaries to exclude thinking, tool results, injected blocks, and raw records.

Treat Codex filesystem access as read-only, not hermetic.

### Ruby API

Open a recording once and explore it locally.

```ruby
require "agent/session_context"

context = Agent::SessionContext.open(:current)
context.prompts.last&.text
context.snapshot.files.map(&:label)
context.loop.failed_calls
context.stats.outcomes
context.handoff.last_prompt_refs
```

Pass an exact identifier such as `"codex:SESSION_ID"`, a bare ID with `agent: :claude`,
or an existing `Agent::Sessions::Session` to `open`. Use `context.session` for the
underlying session. The first inspection captures the recording in memory.
Use `context = context.refresh` to read new messages from that same session.
Codex interruptions come from a separate pass during capture, so an active
recording can change between the message and interruption reads.

Find the prompts followed by tool failures.

```ruby
context.turns.each do |turn|
  failures = turn.tool_calls.select(&:failed?)
  next if failures.empty?

  puts turn.prompt.text
  failures.each { |call| puts "  #{call.name} at entry #{call.asked_in}" }
end
```

Each turn starts at a prompt and ends before the next prompt. Earlier activity
stays in `context.loop`. A late result stays paired with its original request.
The interval describes timing and does not establish why a tool ran.
Turn usage sums recorded response usage once per response ID. It stays nil
when only session-wide totals are available. Without strictly increasing prompt
timestamps, interruptions remain available at the session level only.

| `call.outcome` | `answered?` | `succeeded?` | `failed?` |
|---|---|---|---|
| `:ok` | true | true | false |
| `:error` | true | false | true |
| `:unknown` | true | false | false |
| `:unanswered` | false | false | false |

Only explicit result flags establish success or failure. A file's `action`
describes the request. Check `snapshot.tool_activity` for each attempt's
`attributes[:outcome]`. Even a reported success cannot confirm the final file contents.

`context.stats` reports prompt, message, model entry, tool call and interruption
counts. Elapsed seconds measure the span between timestamped messages, including
idle time. `context.interruptions` is nil when the reader lacks structured events.
An interruption need not be the end of the session.

`context.handoff` includes the last prompt's references, file requests, failed
and unanswered calls, interruptions, the inferred ending and warnings. Review
paths and identifiers before sharing. Only `summarize` invokes a model.

```ruby
context.summarize(using: :codex, timeout: 45).decisions

configured = context.with_summarizer(:codex, timeout: 45)
configured.summarize.next_actions
```

`with_summarizer` returns a copy sharing the captured recording. It also accepts
a callable that takes `prompt:` and `schema:` without a timeout. Use
`context.snapshot(include_injected: true)` to include injected text for one call.

### Module methods

Resolve and inspect a session:

```ruby
require "agent/session_context"

session = Agent::SessionContext.resolve("codex:SESSION_ID")
snapshot = Agent::SessionContext.show(session)
```

Inspect the newest recorded Codex session:

```ruby
session = Agent::SessionContext.current(agent: :codex, env: {})
prompts = Agent::SessionContext.prompts(session)
```

Read a session as the agent loop:

```ruby
loop = Agent::SessionContext.loop(session)
loop.ending #=> :answered, :incomplete, :stopped_in_the_loop, :not_a_model_record, or :empty
```

Create a summary with built-in settings:

```ruby
summary = Agent::SessionContext.summarize(session, using: :codex, timeout: 45)
```

Use a custom summarizer:

```ruby
summary = Agent::SessionContext.summarize(
  session,
  summarizer: ->(prompt:, schema:) { call_your_model(prompt, schema) }
)
```

Replace `call_your_model` with your adapter.

Return a JSON string matching the provided schema.

Pass either `summarizer:` or `timeout:`, never both.

### Supported Public Ruby API

`Agent::SessionContext.open` returns an `Agent::SessionContext::Context`.
Its public views include `Turn`, `Stats`, `Handoff` and `Interruption` in the same namespace.

`Agent::SessionContext.resolve` and `Agent::SessionContext.current` return `Agent::Sessions::Session`.

`Agent::SessionContext.show` returns an `Agent::SessionContext::Snapshot` whose collections contain `Agent::SessionContext::Prompt`, `Agent::SessionContext::InjectedContext`, `Agent::SessionContext::Item`, and `Agent::SessionContext::SourceRef` values as applicable.

`Agent::SessionContext.prompts` returns an array of `Agent::SessionContext::Prompt` values.

`Agent::SessionContext.loop` returns an `Agent::SessionContext::Loop`.

`Agent::SessionContext.summarize` returns an `Agent::SessionContext::Snapshot` populated with summary `Agent::SessionContext::Item` values and summary metadata.

`Agent::SessionContext::Snapshot`, `Agent::SessionContext::Prompt`, `Agent::SessionContext::InjectedContext`, `Agent::SessionContext::Item`, and `Agent::SessionContext::SourceRef` are part of the supported public data model.

`Agent::SessionContext::Loop` and `Agent::SessionContext::ToolCall` are part of the supported public data model. `Agent::SessionContext::LoopView` is internal.

`Agent::SessionContext::VERSION` is public.

`Agent::SessionContext::CLI::FORMATS` is the supported frozen list of CLI output format names.

The public error classes listed in [Errors](#errors) are part of the compatibility contract.

### Internal Architecture

`resolve -> capture -> extract/collect -> optionally summarize -> build snapshot -> render`.

`show` can expose injected text only when you opt into `include_injected`, while `summarize` keeps injected blocks and tool-result bodies out of the model prompt.

Except for `Agent::SessionContext::CLI::FORMATS`, the CLI implementation, builders, collectors, parsers, runners, renderers, and built-in summarizer adapters are internal details without compatibility guarantees.

## Options

| Option | Description |
|---|---|
| `--current` | Use environment identity, then the newest disk metadata. |
| `--agent claude\|codex` | Restrict explicit lookup or disk fallback. |
| `--format FORMAT` | Choose text, Markdown, JSON, or JSON Lines when supported. |
| `--include-injected` | Include deduplicated injected text with `show`. |
| `--using BACKEND` | Choose `auto`, `claude`, or `codex` for summaries. |
| `--timeout SECONDS` | Set each provider call timeout from 1 through 3600 seconds. |

Run `agent-session-context help` for command details.

### Configuration

Expect only `summarize` to load configuration.

Configuration paths retain the original `agent-context` name for compatibility.

Create `.agent-context.yml` in the recorded project:

```yaml
summarize:
  timeout_seconds: 300
```

Set user defaults in `$XDG_CONFIG_HOME/agent_context/config.yml`.

Otherwise, use `$HOME/.config/agent_context/config.yml`.

Use `XDG_CONFIG_HOME` exclusively when it contains an absolute path.

Let project configuration override user defaults.

Pass `--timeout` to override both files.

Use finite numbers from `1` through `3600`.

Apply the timeout to each provider call.

### Output Formats

| Command | Formats |
|---|---|
| `show` | `text`, `markdown`, `json` |
| `prompts` | `text`, `markdown`, `json`, `jsonl` |
| `loop` | `text`, `markdown`, `json`, `jsonl` |
| `summarize` | `text`, `markdown`, `json` |

### Errors

Handle these public errors:

- `Agent::SessionContext::SessionNotFound`
- `Agent::SessionContext::AmbiguousSession`
- `Agent::SessionContext::CurrentSessionUnavailable`
- `Agent::SessionContext::UnsupportedAgent`
- `Agent::SessionContext::ConfigurationError`
- `Agent::SessionContext::SummarizerUnavailable`
- `Agent::SessionContext::SummarizerFailed`
- `Agent::SessionContext::InvalidSummary`

## Contributing

Fork the repository and create a branch.

Run the test suite:

```bash
bundle exec rake test
```

Open a pull request with tests and documentation.

Follow [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

Report bugs through [GitHub Issues](https://github.com/lucianghinda/agent_session_context/issues).

## License

Use the gem under the MIT License.

See [LICENSE.txt](LICENSE.txt).
