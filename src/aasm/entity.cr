module AASM
  # Instance side of AASM (the gem's plain-object layer:
  # AASM::InstanceBase access + Persistence::PlainPersistence + the
  # aasm_fire_event orchestration from AASM#InstanceMethods).
  module Entity
    @aasm_bases = {} of Symbol => InstanceBase
    @aasm_current_states = {} of Symbol => Symbol

    def aasm(name : Symbol = :default) : InstanceBase
      unless StateMachineStore.machine_for?(self.class.name, name)
        raise UnknownStateMachineError.new(
          "There is no state machine with the name '#{name}' defined in #{self.class.name}!")
      end
      @aasm_bases[name] ||= InstanceBase.new(self, name)
    end

    # -- plain persistence ---------------------------------------------------

    def aasm_read_state(name : Symbol) : Symbol
      if (s = @aasm_current_states[name]?) && !s.nil?
        s
      else
        aasm(name).enter_initial_state
      end
    end

    def aasm_write_state(state : Symbol, name : Symbol) : Bool
      true
    end

    def aasm_write_state_without_persistence(state : Symbol, name : Symbol) : Nil
      @aasm_current_states[name] = state
    end

    # -- hooks (no-op defaults, overridable; the gem checks respond_to?) ---

    def aasm_event_fired(event : Symbol, from : Symbol, to : Symbol) : Nil
    end

    def aasm_event_failed(event : Symbol, from : Symbol) : Nil
    end

    # -- runtime seams (generated per class by `macro finished`) ------------

    # Symbol/String callback dispatch (the gem's send + LiteralInvoker).
    def __aasm_dispatch(name : Symbol | String, args : Array(CbArg)) : Bool
      raise NoMethodError.new("undefined method '#{name}' for #{self.class.name}")
    end

    # fire/fire! dispatch by (machine, event-name) — Crystal has no
    # String#to_sym, so the event-method call is generated at the end
    # of the program from the aasm declarations.
    def __aasm_event_call(machine : Symbol, name : String, bang : Bool,
                          args : Array(CbArg)) : Bool
      raise UndefinedEvent.new("Event :#{name}#{bang ? "!" : ""} doesn't exist")
    end

    # normalizes any callback return into Ruby truthiness
    def __aasm_cb_result(v) : Bool
      !v.nil? && v != false
    end

    # timestamps: true — overridden by the macro-generated per-state
    # writer when the option is on; no-op otherwise
    def __aasm_apply_timestamp(state : Symbol) : Nil
    end

    # -- event firing (the gem's aasm_fire_event, 1:1 ordering) -------------

    def __aasm_fire_event(machine_name : Symbol, event_name : Symbol, persist : Bool,
                          args : Array(CbArg), block : Proc(Nil)? = nil) : Bool
      machine = StateMachineStore.machine_for!(self.class.name, machine_name)
      event = machine.events[event_name]? ||
              raise UndefinedEvent.new("Event :#{event_name} doesn't exist")
      begin
        inst = aasm(machine_name)
        current = inst.current_state
        old_state = inst.state_object_for_name(current)
        processed = __process_args(event, current, args)

        __fire_default_callbacks(event, processed)

        resolved = event.resolve(self, args)
        if resolved
          __fire_exit_callbacks(old_state, processed)
          new_state_name = event.fire(self, resolved[:transition], resolved[:to_state], args)
          __aasm_fired(machine_name, event, old_state, new_state_name,
            resolved[:transition], persist, processed, args, block)
        else
          __aasm_failed(machine_name, event_name, old_state, event.failed_callbacks)
        end
      rescue e
        error_args = __process_args(event, aasm(machine_name).current_state, args)
        handled = event.fire_callbacks(:error, self, [e] + error_args) ||
                  event.fire_global_callbacks(:error_on_all_events, self, [e] + error_args)
        raise e unless handled
        false
      ensure
        ensure_args = __process_args(event, aasm(machine_name).current_state, args)
        event.fire_callbacks(:ensure, self, ensure_args)
        event.fire_global_callbacks(:ensure_on_all_events, self, ensure_args)
      end
    end

    def __fire_default_callbacks(event : Core::Event, args : Array(CbArg)) : Nil
      event.fire_global_callbacks(:before_all_events, self, args)
      event.fire_callbacks(:before, self, args)
    end

    def __fire_exit_callbacks(old_state : Core::State, args : Array(CbArg)) : Nil
      old_state.fire_callbacks(:before_exit, self, args)
      old_state.fire_callbacks(:exit, self, args)
    end

    def __aasm_fired(machine_name : Symbol, event : Core::Event, old_state : Core::State,
                     new_state_name : Symbol, transition : Core::Transition,
                     persist : Bool, processed : Array(CbArg),
                     args : Array(CbArg), block : Proc(Nil)?) : Bool
      inst = aasm(machine_name)
      new_state = inst.state_object_for_name(new_state_name)

      new_state.fire_callbacks(:before_enter, self, processed)
      new_state.fire_callbacks(:enter, self, processed)

      persist_successful = true
      if persist
        persist_successful = inst.set_current_state_with_persistence(new_state_name)
        if persist_successful
          block.try(&.call)
          event.fire_callbacks(:before_success, self, processed)
          transition.invoke_success_callbacks(self, processed)
          event.fire_callbacks(:success, self, processed)
        end
      else
        inst.current_state = new_state_name
        block.try(&.call)
      end

      # the gem fires the binding event right after the persist block,
      # with a bang when the parent event was fired with one
      if (binding_event = event.binding_event)
        __aasm_event_call(machine_name, binding_event.to_s, persist, [] of CbArg)
      end

      if persist_successful
        old_state.fire_callbacks(:after_exit, self, processed)
        new_state.fire_callbacks(:after_enter, self, processed)
        after_args = __process_args(event, old_state.name, args)
        event.fire_callbacks(:after, self, after_args)
        event.fire_global_callbacks(:after_all_events, self, after_args)

        aasm_event_fired(event.name, old_state.name, inst.current_state)
      else
        aasm_event_failed(event.name, old_state.name)
      end

      persist_successful
    end

    def __aasm_failed(machine_name : Symbol, event_name : Symbol,
                      old_state : Core::State, failures : Array(String)) : Bool
      aasm_event_failed(event_name, old_state.name)

      machine = StateMachineStore.machine_for!(self.class.name, machine_name)
      if machine.config.whiny_transitions
        raise InvalidTransition.new(self, event_name, machine_name, failures)
      else
        false
      end
    end

    # Takes args and a from state and removes the first element from
    # args if it is a valid to_state for the event given the from_state
    # (the gem's process_args; String to-states need String#to_sym and
    # are not supported).
    def __process_args(event : Core::Event, from_state : Symbol,
                       args : Array(CbArg)) : Array(CbArg)
      first = args.first?
      return args unless first.is_a?(Symbol)
      if event.transitions_from_state(from_state).any? { |t| t.to.includes?(first) }
        args.size > 1 ? args[1..] : [] of CbArg
      else
        args
      end
    end
  end
end
