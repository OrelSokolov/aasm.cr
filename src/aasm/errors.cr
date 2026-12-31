# Ruby's NameError/NoMethodError lookalikes. Crystal has no runtime
# method dispatch and no such constants, so the port ships these to keep
# the oracle-observable class names identical (Base#human_event_name
# raising NameError without I18n; callback dispatch raising
# NoMethodError for unknown methods).
class NameError < Exception
end

class NoMethodError < NameError
end

module AASM
  class UnknownStateMachineError < Exception
  end

  class InvalidTransition < Exception
    getter object : Entity
    getter event_name : Symbol
    getter originating_state : Symbol
    getter failures : Array(String)
    getter state_machine_name : Symbol

    def initialize(@object : Entity, @event_name : Symbol, @state_machine_name : Symbol, failures = [] of String)
      @originating_state = @object.aasm(@state_machine_name).current_state
      @failures = failures
      super("Event '#{@event_name}' cannot transition from '#{@originating_state}'.#{reasoning}")
    end

    private def reasoning : String?
      " Failed callback(s): [#{@failures.join(", ")}]." unless @failures.empty?
    end
  end

  class UndefinedState < Exception
  end

  class UndefinedEvent < UndefinedState
  end

  class NoDirectAssignmentError < Exception
  end
end
