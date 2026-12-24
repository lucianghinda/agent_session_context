# frozen_string_literal: true

module Agent
  module SessionContext
    # Prompt-led intervals. Entries before the first prompt stay on Loop.
    Turn = Data.define(:prompt, :files, :tool_calls, :usage, :interruptions, :round_trips) do
      class << self
        def for(prompts:, files:, loop:, interruptions:)
          starts = prompts.map { |prompt| prompt.source_refs.first.message_index }
          trips = group_trips(loop.round_trips, starts)
          requests = group_files(files, starts)
          calls = loop.tool_calls.group_by(&:asked_in)
          events = group_interruptions(interruptions, prompts)
          counted = {}

          prompts.each_with_index.map do |prompt, index|
            entries = trips[index]
            new(prompt:, files: requests[index].freeze, round_trips: entries.freeze,
                tool_calls: entries.flat_map { |trip| calls.fetch(trip.index, []) }.freeze,
                usage: usage_for(entries, counted), interruptions: events&.fetch(index)&.freeze)
          end.freeze
        end

        private

        # Claude repeats a response's usage across content blocks, even when
        # a tool result separates the blocks into different round trips.
        def usage_for(entries, counted)
          entries.filter_map do |trip|
            next unless trip.usage

            id = trip.messages.first.raw.dig("message", "id") if trip.recorded
            next if id && counted[id]

            counted[id] = true if id
            trip.usage
          end.reduce(:+)
        end

        # A Claude response can span several messages. Source references
        # count messages, whereas asked_in counts round trips.
        def group_trips(trips, starts)
          groups = Array.new(starts.size) { [] }
          message_count = 0
          index = -1
          trips.each do |trip|
            message_count += trip.messages.size
            index += 1 while starts[index + 1] && starts[index + 1] <= message_count
            groups[index] << trip if index >= 0
          end
          groups
        end

        def group_files(files, starts)
          groups = Array.new(starts.size) { [] }
          files.each do |file|
            references = file.source_refs.group_by { |ref| interval(starts, ref.message_index) }
            references.each do |index, refs|
              groups[index] << file.with(source_refs: refs) if index >= 0
            end
          end
          groups
        end

        # Provider turn IDs are opaque. Without ordered boundaries the
        # interruptions are still visible on the session, without attribution.
        def group_interruptions(interruptions, prompts)
          return unless interruptions

          groups = Array.new(prompts.size) { [] }
          times = prompts.map(&:at)
          return groups if times.any?(&:nil?) || times.each_cons(2).any? { |a, b| a >= b }

          interruptions.each do |event|
            next unless event.at

            index = interval(times, event.at)
            groups[index] << event if index >= 0
          end
          groups
        end

        def interval(starts, value)
          (starts.bsearch_index { |start| start > value } || starts.size) - 1
        end
      end
    end
  end
end
