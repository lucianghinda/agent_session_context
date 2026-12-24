# frozen_string_literal: true

module Agent
  module SessionContext
    Stats = Data.define(:prompt_count, :message_count, :model_entry_count, :tool_call_count, :outcomes,
                        :interruption_count, :first_message_at, :last_message_at) do
      def self.for(context)
        loop = context.loop
        first = last = nil
        loop.round_trips.each do |trip|
          trip.messages.each do |message|
            next unless message.at

            first ||= message.at
            last = message.at
          end
        end
        new(prompt_count: context.prompts.size, message_count: context.snapshot.message_count,
            model_entry_count: loop.speakers.count { |_index, speaker| speaker == :model },
            tool_call_count: loop.tool_calls.size, outcomes: loop.tool_calls.map(&:outcome).tally.freeze,
            interruption_count: context.interruptions&.size, first_message_at: first, last_message_at: last)
      end

      def elapsed_seconds
        last_message_at - first_message_at if first_message_at && last_message_at >= first_message_at
      end
    end
  end
end
