# frozen_string_literal: true

module Agent
  module SessionContext
    # A replayable reader. Round trips retain the original messages in file
    # order, so source references and tool pairing use the same recording.
    class Recording
      attr_reader :session, :warnings

      def initialize(session, catalog:)
        @session = session
        @catalog = catalog
      end

      def transcript
        round_trips
        @transcript ||= Transcript.capture(session, reader: self, now: @captured_at)
      end

      def each_message(&block)
        return enum_for(:each_message) unless block

        round_trips.each { |trip| trip.messages.each(&block) }
      end

      def interruptions
        round_trips
        @interruptions
      end

      def round_trips
        return @round_trips if @round_trips

        reader = @catalog.read(session)
        @captured_at = Time.now
        trips = reader.round_trips
        @interruptions = reader.interruptions&.map do |event|
          Interruption.new(at: event.at, reason: event.reason, turn_id: event.turn_id)
        end&.freeze
        @warnings = reader.warnings.freeze
        @round_trips = trips.freeze
      end
    end
  end
end
