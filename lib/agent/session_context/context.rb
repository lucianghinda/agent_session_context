# frozen_string_literal: true

module Agent
  module SessionContext
    class Context
      attr_reader :session

      def initialize(session, env:, catalog:, recording: nil, using: nil, timeout: nil)
        @session = session
        @env = env
        @catalog = catalog
        @recording = recording || Recording.new(session, catalog:)
        @using = using
        @timeout = timeout
      end

      def inspect = "#<#{self.class} #{session.uid}>"

      def refresh
        self.class.new(session, env: @env, catalog: @catalog, using: @using, timeout: @timeout)
      end

      def snapshot(include_injected: false)
        return builder.show(session, include_injected:) unless include_injected.equal?(false)

        @snapshot ||= builder.show(session)
      end

      def prompts = snapshot.prompts
      def loop = @loop ||= Loop.for(@recording)
      def interruptions = @recording.interruptions

      def turns
        @turns ||= Turn.for(prompts:, files: snapshot.files, loop: self.loop, interruptions:)
      end

      def stats = @stats ||= Stats.for(self)
      def handoff = @handoff ||= Handoff.for(self)

      def with_summarizer(backend, timeout: nil)
        raise ArgumentError, "timeout applies only to built-in summarizers" if backend.respond_to?(:call) && timeout

        self.class.new(session, env: @env, catalog: @catalog, recording: @recording, using: backend, timeout:)
      end

      def summarize(using: @using, timeout: @timeout, summarizer: nil)
        backend = summarizer || using
        custom = backend.respond_to?(:call)
        SessionContext.summarize(session, env: @env, transcript: @recording.transcript,
                                          using: custom ? nil : backend, summarizer: custom ? backend : nil, timeout:)
      end

      private

      def builder = @builder ||= Builder.new(transcript: @recording.transcript)
    end
  end
end
