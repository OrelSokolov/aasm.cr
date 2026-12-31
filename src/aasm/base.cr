module AASM
  # Class-level query facade (the gem's AASM::Base instance stored per
  # class+machine). Reached through the generated `Klass.aasm(name)`
  # class method.
  class Base
    getter klass_name : String
    getter state_machine : StateMachine

    def initialize(@klass_name : String, @state_machine : StateMachine)
      @state_machine.base = self
      # default column (the gem: :aasm_state for :default, else machine
      # name), unless already configured through a previous open
      @state_machine.config.column ||= default_column
    end

    def states : Array(Core::State)
      @state_machine.states
    end

    def events : Array(Core::Event)
      @state_machine.events.values
    end

    def initial_state : Symbol | Proc(Entity, Symbol) | Nil
      @state_machine.initial_state
    end

    def initial_state=(state : Symbol | Proc(Entity, Symbol)) : Nil
      @state_machine.initial_state = state
    end

    # This method is both a getter and a setter (like the gem's)
    def attribute_name(column_name : Symbol? = nil) : Symbol
      if column_name
        @state_machine.config.column = column_name
      else
        @state_machine.config.column ||= :aasm_state
      end
      @state_machine.config.column.not_nil!
    end

    # runtime fetch used by the generated `Klass.aasm(name)` accessor
    def self.fetch(class_name : String, machine : Symbol) : AASM::Base
      machine_obj = StateMachineStore.machine_for!(class_name, machine)
      machine_obj.base ||= AASM::Base.new(class_name, machine_obj)
    end

    def states_for_select : Array(Tuple(String, String))
      states.map(&.for_select)
    end

    def from_states_for_state(state : Symbol, transition : Symbol? = nil) : Array(Symbol)
      if transition
        if (event = @state_machine.events[transition]?)
          event.transitions_to_state(state).flat_map(&.from).compact
        else
          [] of Symbol
        end
      else
        events.flat_map(&.transitions_to_state(state)).flat_map(&.from).compact
      end
    end

    # the gem's Localizer#human_event_name calls I18n.translate; without
    # I18n loaded (plain-Ruby usage) that raises NameError — mirrored
    # here: the port ships no I18n layer.
    def human_event_name(event : Symbol) : String
      raise NameError.new("uninitialized constant I18n")
    end

    private def default_column : Symbol
      @state_machine.name == :default ? :aasm_state : @state_machine.name
    end
  end
end
