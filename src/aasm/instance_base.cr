module AASM
  # Per-instance access point (the gem's AASM::InstanceBase).
  class InstanceBase
    getter record : Entity
    getter name : Symbol

    def initialize(@record : Entity, @name : Symbol)
      @from_state = nil
      @to_state = nil
      @current_event = nil
    end

    property from_state : Symbol?
    property to_state : Symbol | Array(Symbol) | Nil
    property current_event : Symbol?

    def machine : StateMachine
      StateMachineStore.machine_for!(@record.class.name, @name)
    end

    def base : Base
      machine.base ||= Base.new(@record.class.name, machine)
    end

    def current_state : Symbol
      @record.aasm_read_state(@name)
    end

    def current_state=(state : Symbol)
      @record.aasm_write_state_without_persistence(state, @name)
    end

    def enter_initial_state : Symbol
      state_name = determine_state_name(machine.initial_state)
      state_object = state_object_for_name(state_name)

      state_object.fire_callbacks(:before_enter, @record, [] of CbArg)
      self.current_state = state_name
      state_object.fire_callbacks(:after_enter, @record, [] of CbArg)

      state_name
    end

    def human_state : String
      state_object_for_name(current_state).display_name
    end

    def states(permitted : Bool? = nil, args : Array(CbArg) = [] of CbArg) : Array(Core::State)
      if permitted.nil?
        base.states
      else
        selected_events = events(permitted: permitted, args: args)
        to_state_names = [] of Symbol
        selected_events.each do |e|
          transitions = e.transitions_from_state(current_state)
          transition = transitions.find do |t|
            permitted ? t.allowed?(@record, args) : !t.allowed?(@record, args)
          end
          next unless transition
          transition.to.each { |to| to_state_names << to }
        end
        base.states.select { |s| to_state_names.includes?(s.name) }
      end
    end

    def events(state : Symbol? = nil, permitted : Bool? = nil,
               reject : Array(Symbol)? = nil,
               args : Array(CbArg) = [] of CbArg) : Array(Core::Event)
      st = state || current_state
      evs = base.events.select { |e| e.transitions_from_state?(st) }

      if (r = reject)
        evs = evs.reject { |e| r.includes?(e.name) }
      end

      unless permitted.nil?
        p = permitted.not_nil!
        evs = evs.select { |e| p == may_fire_event?(e.name, args) }
      end

      evs
    end

    def permitted_transitions : Array(NamedTuple(event: Symbol, state: Symbol))
      events(permitted: true).flat_map do |event|
        available = event.transitions_from_state(current_state)
        allowed = available.select { |t| t.allowed?(@record, [] of CbArg) }
        allowed.map do |transition|
          {event: event.name, state: transition.to.first}
        end
      end
    end

    def state_object_for_name(name : Symbol) : Core::State
      machine.states.find { |s| s.name == name } ||
        raise UndefinedState.new("State :#{name} doesn't exist")
    end

    def determine_state_name(state : Symbol | Proc(Entity, Symbol) | Nil) : Symbol
      case state
      when Symbol               then state
      when Proc(Entity, Symbol) then state.call(@record)
      else
        raise NotImplementedError.new("Unrecognized state-type given. Expected Symbol or Proc.")
      end
    end

    def may_fire_event?(name : Symbol, args : Array(CbArg) = [] of CbArg) : Bool
      if (event = machine.events[name]?)
        event.may_fire?(@record, args)
      else
        false # unknown event
      end
    end

    def fire(event_name : Symbol | String, *args) : Bool
      @record.__aasm_event_call(@name, event_name.to_s, false, AASM.build_args(args))
    end

    def fire!(event_name : Symbol | String, *args) : Bool
      @record.__aasm_event_call(@name, event_name.to_s, true, AASM.build_args(args))
    end

    def set_current_state_with_persistence(state : Symbol) : Bool
      save_success = @record.aasm_write_state(state, @name)
      self.current_state = state if save_success
      save_success
    end
  end
end
