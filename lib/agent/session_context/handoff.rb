# frozen_string_literal: true

module Agent
  module SessionContext
    # Carry evidence references instead of embedding prompt and result bodies.
    Handoff = Data.define(:session_uid, :last_prompt_refs, :files, :failed_calls, :unanswered_calls,
                          :interruptions, :ending, :warnings) do
      def self.for(context)
        loop = context.loop
        new(session_uid: context.session.uid, last_prompt_refs: context.prompts.last&.source_refs || [].freeze,
            files: context.snapshot.files, failed_calls: loop.failed_calls, unanswered_calls: loop.unanswered_calls,
            interruptions: context.interruptions, ending: loop.ending, warnings: loop.warnings)
      end

      def ending_inferred? = true
    end
  end
end
