module AASM
  module Core
    # One edge of the machine: `from` is a single state (the DSL expands
    # `from: [:a, :b]` into two transitions, like the gem), `to` is
    # normalized to an array (`to: :x` == `to: [:x]`).
    class Transition
      getter from : Symbol?
      getter to : Array(Symbol)
      getter event : Event
      getter failures : Array(String)
      getter after_cb : Cb?
      getter success_cb : Cb?

      def initialize(@event : Event, from : Symbol?, to : Array(Symbol),
                     guards : Array(Cb), unless_ : Array(Cb),
                     after : Cb?, success : Cb?)
        @from = from
        @to = to
        @guards = guards
        @unless = unless_
        @after = after
        @success = success
        @failures = [] of String
      end

      # guards + unless; sets aasm.from_state/to_state on the record
      # before invoking (the gem does the same in
      # invoke_callbacks_compatible_with_guard)
      def allowed?(record : Entity, args : Array(CbArg)) : Bool
        inst = record.aasm(event.state_machine.name)
        inst.from_state = @from
        inst.to_state = @to.size == 1 ? @to.first : @to

        Invoker.guard_invoke(@guards, record, args, failures) &&
          Invoker.unless_invoke(@unless, record, args, failures)
      end

      # runs after the transition has been chosen (the gem:
      # after_all_transitions globals, then the transition's after
      # callbacks; :on_transition is merged into :after at DSL time)
      def execute(record : Entity, args : Array(CbArg)) : Nil
        globals = event.state_machine.global_callbacks
        if (cbs = globals[:after_all_transitions]?)
          Invoker.invoke(cbs, record, args)
        end
        Invoker.invoke(@after, record, args)
      end

      def ==(other : Transition)
        @from == other.from && @to == other.to
      end

      def from?(value : Symbol) : Bool
        @from == value
      end

      def invoke_success_callbacks(record : Entity, args : Array(CbArg)) : Nil
        Invoker.invoke(@success, record, args)
      end

      # append a DSL-block guard/after/success (the transitions block DSL)
      def add_guard(*cbs : Cb) : Nil
        @guards.concat(cbs.to_a)
      end

      def add_after(cb : Cb) : Nil
        @after = cb
      end

      def add_success(cb : Cb) : Nil
        @success = cb
      end
    end
  end
end
