module AASM
  module Core
    class Event
      getter name : Symbol
      getter state_machine : StateMachine
      getter transitions : Array(Transition)
      getter default_display_name : String
      getter event_guards : Array(Cb)
      getter event_unless : Array(Cb)
      getter binding_event : Symbol?

      @callbacks : Hash(Symbol, Cb)

      def initialize(@name : Symbol, @state_machine : StateMachine,
                     guards : Array(Cb) = [] of Cb, unless_ : Array(Cb) = [] of Cb,
                     callbacks : Hash(Symbol, Cb) = {} of Symbol => Cb,
                     @binding_event : Symbol? = nil)
        @transitions = [] of Transition
        @event_guards = guards
        @event_unless = unless_
        @callbacks = callbacks
        @default_display_name = @name.to_s.gsub('_', " ").capitalize
      end

      def transitions_from_state?(state : Symbol) : Bool
        transitions_from_state(state).any?
      end

      def transitions_from_state(state : Symbol) : Array(Transition)
        @transitions.select { |t| t.from.nil? || t.from == state }
      end

      def transitions_to_state?(state : Symbol) : Bool
        transitions_to_state(state).any?
      end

      # the gem compares the raw `to` with ==; with `to` normalized to
      # an array only single-target transitions match here
      def transitions_to_state(state : Symbol) : Array(Transition)
        @transitions.select { |t| t.to == [state] }
      end

      def fire_global_callbacks(callback_name : Symbol, record : Entity, args : Array(CbArg)) : Bool
        code = state_machine.global_callbacks[callback_name]?
        Invoker.invoke(code, record, args)
      end

      # event-level callbacks (:before/:after/:success/:error/...).
      # Returns the invoker result with a `false` default — the
      # error-callback `|| raise` chain in the event firing relies on
      # nil subjects returning false.
      def fire_callbacks(callback_name : Symbol, record : Entity, args : Array(CbArg)) : Bool
        code = @callbacks[callback_name]?
        Invoker.invoke(code, record, args)
      end

      def failed_callbacks : Array(String)
        failures = [] of String
        @transitions.each { |t| failures.concat(t.failures) }
        failures
      end

      def to_s : String
        @name.to_s
      end

      def ==(other : Symbol) : Bool
        @name == other
      end

      # -- DSL ---------------------------------------------------------------

      # One transition per `from` state; `to` normalized to an array.
      # Event-level guards/unless are attached (guards prepended, unless
      # appended — the gem's attach_event_guards ordering).
      def add_transition(from : Symbol?, to : Array(Symbol), guards : Array(Cb),
                         unless_ : Array(Cb), after : Cb?, success : Cb?) : Transition
        merged_guards = @event_guards + guards
        merged_unless = unless_ + @event_unless
        transition = Transition.new(self, from, to, merged_guards, merged_unless, after, success)
        @transitions << transition
        transition
      end

      def append_callback(name : Symbol, cb : Cb) : Nil
        @callbacks[name] = cb
      end

      # -- firing ------------------------------------------------------------

      # The guard-resolution half of the gem's `_fire` (its may_fire?):
      # selects transitions from the current state, detects a to_state
      # argument (reclassified into args when not a valid target), runs
      # guards on each matching transition in order, records failures.
      # Returns the resolved transition + the target state, or nil.
      def resolve(record : Entity, args : Array(CbArg)) : {transition: Transition, to_state: Symbol}?
        @transitions.each { |t| t.failures.clear }
        inst = record.aasm(state_machine.name)
        current = inst.current_state
        transitions = transitions_from_state(current)
        return nil if transitions.empty?

        to_state : Symbol? = nil
        rest = args
        first = args.first?
        if first.is_a?(Symbol) && transitions.any? { |t| t.to.includes?(first) }
          to_state = first
          rest = args.size > 1 ? args[1..] : [] of CbArg
        end

        transitions.each do |t|
          next if to_state && !t.to.includes?(to_state)
          if t.allowed?(record, rest)
            return {transition: t, to_state: to_state || t.to.first}
          end
        end
        nil
      end

      def may_fire?(record : Entity, args : Array(CbArg) = [] of CbArg) : Bool
        !resolve(record, args).nil?
      end

      # The execution half of the gem's `_fire`: runs the transition's
      # after_all_transitions + after callbacks and returns the new
      # state name.
      def fire(record : Entity, transition : Transition, to_state : Symbol,
               args : Array(CbArg)) : Symbol
        transition.execute(record, args)
        to_state
      end
    end
  end
end
