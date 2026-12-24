# frozen_string_literal: true

module Agent
  module SessionContext
    Interruption = Data.define(:at, :reason, :turn_id) do
      def user_stop? = reason == "interrupted"
    end
  end
end
