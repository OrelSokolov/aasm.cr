module AASM
  # Runtime DSL context. The `aasm do ... end` block is pasted into the
  # class body by the macro, so bare DSL calls resolve to class methods
  # (AASM::ClassMethods, extended on include) which route through
  # `Dsl.current`. Replaces the gem's instance_eval on AASM::Base.
  class Dsl
    class_property current : Dsl?

    getter class_name : String
    getter machine : StateMachine
    getter base : Base
    property event : Core::Event?
    property transition : Core::Transition?

    def initialize(@class_name : String, @machine : StateMachine, @base : Base)
    end

    def self.open(class_name : String, machine_name : Symbol) : Dsl
      machine = StateMachineStore.open_machine(class_name, machine_name)
      base = machine.base ||= Base.new(class_name, machine)
      dsl = new(class_name, machine, base)
      @@current = dsl
    end

    def self.close : Nil
      @@current = nil
    end

    # -- aasm(...) options --------------------------------------------------

    def set_column(column : Symbol) : Nil
      machine.config.column = column
    end

    def set_whiny_transitions(value : Bool) : Nil
      machine.config.whiny_transitions = value
    end

    def set_namespace(value : Symbol | Bool) : Nil
      machine.config.namespace = value
    end

    # aasm timestamps: true — register the ` "#{state}_at" = now` setter
    # as an after_all_transitions global callback (the gem's
    # setup_timestamps); the per-state writer is macro-generated
    def enable_timestamps(machine_name : Symbol) : Nil
      machine.config.timestamps = true
      machine.add_global_callback(:after_all_transitions, ->(rec : Entity, _args : Array(CbArg)) : CbResult {
        inst = rec.aasm(machine_name)
        to = inst.to_state
        to = to.first if to.is_a?(Array(Symbol))
        rec.__aasm_apply_timestamp(to) if to.is_a?(Symbol)
        true
      })
    end

    # -- configuration defaults applied on first open (mirroring the
    # gem's Base#initialize configure calls) ------------------------------

    def apply_defaults : Nil
      config = machine.config
      config.whiny_transitions = true if config.whiny_transitions.nil?
      config.create_scopes = true if config.create_scopes.nil?
      # aasm 6.0.0: whiny_persistence defaults to true
      config.whiny_persistence = true if config.whiny_persistence.nil?
      config.skip_validation_on_save = false if config.skip_validation_on_save.nil?
      config.use_transactions = true if config.use_transactions.nil?
      config.requires_new_transaction = true if config.requires_new_transaction.nil?
      config.requires_lock = false if config.requires_lock.nil?
      config.timestamps = false if config.timestamps.nil?
      config.no_direct_assignment = false if config.no_direct_assignment.nil?
      config.namespace = false if config.namespace.nil?
    end
  end

  # DSL class methods, extended onto every AASM-including class. They are
  # only meaningful between `AASM::Dsl.open`/`close` (i.e. inside an
  # `aasm do ... end` block, which runs at program start).
  #
  # NOTE (documented deviation): in Ruby these DSL methods live on the
  # AASM::Base object the block is instance_eval'd against; in Crystal
  # they are real class methods, so a class that defines its own
  # `state`/`event`/`before`/... class method collides with the DSL.
  module ClassMethods
    def aasm_open_dsl(class_name : String, machine : Symbol) : Nil
      AASM::Dsl.open(class_name, machine).apply_defaults
    end

    def state(*names : Symbol, **options) : Nil
      dsl = AASM::Dsl.current.not_nil!
      display = options[:display]?.as?(String)
      initial = options[:initial]? == true
      callbacks = {} of Symbol => Cb
      {:before_enter, :enter, :after_enter, :before_exit, :exit, :after_exit}.each do |key|
        if (v = options[key]?)
          callbacks[key] = AASM.to_cb(v)
        end
      end
      names.each { |name| dsl.machine.add_state(name, display, callbacks, initial) }
    end

    def event(name : Symbol, **options) : Nil
      register_event(name, options)
    end

    def event(name : Symbol, **options, &) : Nil
      event = register_event(name, options)
      dsl = AASM::Dsl.current.not_nil!
      dsl.event = event
      yield
      dsl.event = nil
    end

    private def register_event(name : Symbol, options) : Core::Event
      dsl = AASM::Dsl.current.not_nil!
      binding_event = options[:binding_event]?.as?(Symbol)
      guards = extract_cbs(options, :guard) + extract_cbs(options, :guards) +
               extract_cbs(options, :if)
      unless_ = extract_cbs(options, :unless)
      callbacks = {} of Symbol => Cb
      {:before, :after, :success, :before_success, :ensure, :error,
       :before_transaction, :after_transaction, :after_commit}.each do |key|
        if (v = options[key]?)
          callbacks[key] = AASM.to_cb(v)
        end
      end
      dsl.machine.add_event(name, guards, unless_, callbacks, binding_event)
    end

    def transitions(**defs) : Nil
      add_transition(defs)
    end

    def transitions(**defs, &) : Nil
      transition = add_transition(defs)
      dsl = AASM::Dsl.current.not_nil!
      dsl.transition = transition
      yield
      dsl.transition = nil
    end

    private def add_transition(defs) : Core::Transition
      dsl = AASM::Dsl.current.not_nil!
      event = dsl.event.not_nil! # `transitions` outside an event block
      # the gem expands `from: [:a, :b]` into one transition per state
      from_raw = defs[:from]?
      froms = case from_raw
              when Symbol then [from_raw]
              when Array  then from_raw.map { |x| x.as(Symbol) }
              when Nil    then [nil]
              else
                raise ArgumentError.new("bad :from value #{from_raw.inspect}")
              end
      to_raw = defs[:to]?
      to = case to_raw
           when Symbol then [to_raw]
           when Array  then to_raw.map { |x| x.as(Symbol) }
           else
             raise ArgumentError.new("transitions require :to")
           end
      guards = extract_cbs(defs, :guard) + extract_cbs(defs, :guards) +
               extract_cbs(defs, :if)
      unless_ = extract_cbs(defs, :unless)
      after = to_cb?(defs, :after) || to_cb?(defs, :on_transition)
      success = to_cb?(defs, :success)
      transition = nil
      froms.each do |from|
        transition = event.add_transition(from, to, guards, unless_, after, success)
      end
      transition.not_nil!
    end

    # -- transition-block DSL (inside `transitions ... do ... end`) ------

    def guard(*cbs, &block : CbProc) : Nil
      transition = AASM::Dsl.current.not_nil!.transition.not_nil!
      transition.add_guard(*cbs.map { |c| AASM.to_cb(c) }, block)
    end

    def guard(*cbs) : Nil
      transition = AASM::Dsl.current.not_nil!.transition.not_nil!
      transition.add_guard(*cbs.map { |c| AASM.to_cb(c) })
    end

    # -- event-block DSL (inside `event ... do ... end`) -----------------

    def before(*cbs, &block : CbProc) : Nil
      append_event_cb(:before, cbs, block)
    end

    def before(*cbs) : Nil
      append_event_cb(:before, cbs, nil)
    end

    def after(*cbs, &block : CbProc) : Nil
      append_ctx_cb(:after, cbs, block)
    end

    def after(*cbs) : Nil
      append_ctx_cb(:after, cbs, nil)
    end

    def success(*cbs, &block : CbProc) : Nil
      append_ctx_cb(:success, cbs, block)
    end

    def success(*cbs) : Nil
      append_ctx_cb(:success, cbs, nil)
    end

    def before_success(*cbs, &block : CbProc) : Nil
      append_event_cb(:before_success, cbs, block)
    end

    def before_success(*cbs) : Nil
      append_event_cb(:before_success, cbs, nil)
    end

    # `ensure` is a Crystal keyword: the DSL-block form is not available;
    # declare it through the event options (`event :x, ensure: ...`).
    # error is a plain method:
    def error(*cbs, &block : CbProc) : Nil
      append_event_cb(:error, cbs, block)
    end

    def error(*cbs) : Nil
      append_event_cb(:error, cbs, nil)
    end

    # transition-block alias of the gem's on_transition (deprecation
    # dropped; merged into :after)
    def on_transition(*cbs, &block : CbProc) : Nil
      append_ctx_cb(:after, cbs, block)
    end

    def on_transition(*cbs) : Nil
      append_ctx_cb(:after, cbs, nil)
    end

    # -- machine-level DSL ------------------------------------------------

    def initial_state(value : Symbol | Proc(Entity, Symbol)) : Nil
      AASM::Dsl.current.not_nil!.machine.initial_state = value
    end

    def attribute_name(column : Symbol) : Symbol
      AASM::Dsl.current.not_nil!.base.attribute_name(column)
    end

    def before_all_events(*cbs, &block : CbProc) : Nil
      add_global(:before_all_events, cbs, block)
    end

    def before_all_events(*cbs) : Nil
      add_global(:before_all_events, cbs, nil)
    end

    def after_all_events(*cbs, &block : CbProc) : Nil
      add_global(:after_all_events, cbs, block)
    end

    def after_all_events(*cbs) : Nil
      add_global(:after_all_events, cbs, nil)
    end

    def after_all_transitions(*cbs, &block : CbProc) : Nil
      add_global(:after_all_transitions, cbs, block)
    end

    def after_all_transitions(*cbs) : Nil
      add_global(:after_all_transitions, cbs, nil)
    end

    def error_on_all_events(*cbs, &block : CbProc) : Nil
      add_global(:error_on_all_events, cbs, block)
    end

    def error_on_all_events(*cbs) : Nil
      add_global(:error_on_all_events, cbs, nil)
    end

    def ensure_on_all_events(*cbs, &block : CbProc) : Nil
      add_global(:ensure_on_all_events, cbs, block)
    end

    def ensure_on_all_events(*cbs) : Nil
      add_global(:ensure_on_all_events, cbs, nil)
    end

    def before_all_transactions(*cbs, &block : CbProc) : Nil
      add_global(:before_all_transactions, cbs, block)
    end

    def before_all_transactions(*cbs) : Nil
      add_global(:before_all_transactions, cbs, nil)
    end

    def after_all_transactions(*cbs, &block : CbProc) : Nil
      add_global(:after_all_transactions, cbs, block)
    end

    def after_all_transactions(*cbs) : Nil
      add_global(:after_all_transactions, cbs, nil)
    end

    # the gem's DslHelper wraps DSL-declared event callbacks in arrays
    # (an array subject is always truthy for the invoker — that is what
    # makes a falsy DSL-block error callback swallow exceptions)
    private def append_event_cb(key : Symbol, cbs, block : CbProc?) : Nil
      event = AASM::Dsl.current.not_nil!.event.not_nil!
      parts = [] of Cb
      cbs.each { |c| parts << AASM.to_cb(c) }
      parts << block if block
      event.append_callback(key, parts)
    end

    # routes to the transition context when inside a transitions block,
    # else to the event context (the gem separates these through
    # separate DSL objects)
    private def append_ctx_cb(key : Symbol, cbs, block : CbProc?) : Nil
      dsl = AASM::Dsl.current.not_nil!
      if (transition = dsl.transition)
        parts = [] of Cb
        cbs.each { |c| parts << AASM.to_cb(c) }
        parts << block if block
        if parts.size == 1
          case key
          when :after   then transition.add_after(parts.first)
          when :success then transition.add_success(parts.first)
          end
        else
          case key
          when :after   then transition.add_after(parts)
          when :success then transition.add_success(parts)
          end
        end
      else
        append_event_cb(key, cbs, block)
      end
    end

    private def add_global(kind : Symbol, cbs, block : CbProc?) : Nil
      machine = AASM::Dsl.current.not_nil!.machine
      cbs.each { |c| machine.add_global_callback(kind, AASM.to_cb(c)) }
      machine.add_global_callback(kind, block) if block
    end

    private def extract_cbs(options, key : Symbol) : Array(Cb)
      if (v = options[key]?)
        AASM.to_cbs(v)
      else
        [] of Cb
      end
    end

    private def to_cb?(defs, key : Symbol) : Cb?
      if (v = defs[key]?)
        AASM.to_cb(v)
      end
    end
  end
end
