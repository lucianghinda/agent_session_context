# frozen_string_literal: true

module Agent
  module SessionContext
    # One tool call, paired with whatever answered it. The pairing is by
    # CALL ID, never by position — a model can have two calls in flight at
    # once, and pairing by position would match the wrong call to the wrong
    # result.
    #
    # result_bytes is nil, not 0, when nothing answered the call: an
    # unanswered call and a call answered with an empty body are different
    # facts, and defaulting the body to "" would report a 0-byte answer for
    # a call that was never answered.
    #
    # Only sizes are carried, never bodies — transcripts hold credentials
    # and customer data, and this gem has no redaction before milestone 0.5.
    ToolCall = Data.define(:name, :call_id, :input_bytes, :result_bytes, :asked_in, :answered_in, :outcome) do
      def initialize(name:, call_id:, input_bytes:, result_bytes:, asked_in:, answered_in:, outcome: nil)
        outcome ||= result_bytes.nil? ? :unanswered : :unknown
        super
      end

      def answered? = !result_bytes.nil?
      def failed? = outcome == :error
      def succeeded? = outcome == :ok

      # Keep the original positional pattern shape; outcome is additive and
      # available through deconstruct_keys / to_h instead.
      def deconstruct = [name, call_id, input_bytes, result_bytes, asked_in, answered_in]

      def self.outcome_for(result_part)
        return :unanswered unless result_part

        return :error if result_part.respond_to?(:error?) && result_part.error? == true
        return :ok if result_part.respond_to?(:error?) && result_part.error? == false

        :unknown
      end
    end
  end
end
