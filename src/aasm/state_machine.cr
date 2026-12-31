module AASM
  # One state machine (a named set of states/events/callbacks). Mirrors
  # AASM::StateMachine; machines are cloned on inheritance so subclass
  # extensions never leak into the parent (same as the gem's
  # initialize_copy semantics).
  class StateMachine
    getter name : Symbol
    getter states : Array(Core::State)
    getter events : Hash(Symbol, Core::Event)
    getter global_callbacks : Hash(Symbol, Array(Cb))
    property initial_state : Symbol | Proc(Entity, Symbol) | Nil
    property base : Base?
    property config : Configuration

    def initialize(@name : Symbol)
      @states = [] of Core::State
      @events = {} of Symbol => Core::Event
      @global_callbacks = {} of Symbol => Array(Cb)
      @initial_state = nil
      @config = Configuration.new
    end

    # Deep-enough clone for subclass registration: containers are copied,
    # re-declarations replace entries instead of mutating shared ones.
    def clone_for_inheritance : StateMachine
      m = StateMachine.new(@name)
      @states.each { |s| m.states << s }
      @events.each { |k, e| m.events[k] = e }
      @global_callbacks.each { |k, cbs| m.global_callbacks[k] = cbs.dup }
      m.initial_state = @initial_state
      m.config = @config
      # base is NOT copied: it is rebuilt lazily per class so it wraps
      # the subclass's own (cloned) machine
      m
    end

    def add_state(name : Symbol, display : String?, callbacks : Hash(Symbol, Cb), initial : Bool) : Nil
      set_initial_state(name) if initial || initial_state.nil?

      # allow reloading, extending or redefining a state
      @states.reject! { |s| s.name == name }
      @states << Core::State.new(name, self, display, callbacks)
    end

    def add_event(name : Symbol, guards : Array(Cb), unless_ : Array(Cb),
                  callbacks : Hash(Symbol, Cb),
                  binding_event : Symbol? = nil) : Core::Event
      event = Core::Event.new(name, self, guards, unless_, callbacks, binding_event)
      @events[name] = event
      event
    end

    def add_global_callback(kind : Symbol, cb : Cb) : Nil
      list = (@global_callbacks[kind] ||= [] of Cb)
      return if list.includes?(cb) && (cb.is_a?(Symbol) || cb.is_a?(String))
      list << cb
    end

    def machine_name : Symbol
      @name
    end

    private def set_initial_state(name : Symbol) : Nil
      @initial_state = name
    end
  end

  # Class-name-keyed replacement for the gem's Concurrent::Map store
  # (keyed by class objects). Parent links are recorded at registration
  # so `fetch` can walk the superclass chain, mirroring the gem's
  # ancestors fallback.
  class StateMachineStore
    class Entry
      property machines = {} of Symbol => StateMachine
      property parent : String?
    end

    @@entries = {} of String => Entry

    def self.entries : Hash(String, Entry)
      @@entries
    end

    def self.register(class_name : String) : Nil
      @@entries[class_name] ||= Entry.new
    end

    def self.register_inherited(class_name : String, parent_name : String) : Nil
      return if @@entries[class_name]?
      parent = @@entries[parent_name]?
      entry = Entry.new
      entry.parent = parent_name
      if parent
        parent.machines.each do |name, machine|
          entry.machines[name] = machine.clone_for_inheritance
        end
      end
      @@entries[class_name] = entry
    end

    def self.fetch(class_name : String) : Entry?
      entry = @@entries[class_name]?
      return entry if entry
      parent = @@entries[class_name]?.try(&.parent)
      walk_parent(class_name)
    end

    def self.machine_for?(class_name : String, machine_name : Symbol) : StateMachine?
      entry = @@entries[class_name]?
      while entry
        if (m = entry.machines[machine_name]?)
          return m
        end
        entry = entry.parent ? @@entries[entry.parent.not_nil!]? : nil
      end
      nil
    end

    def self.machine_for!(class_name : String, machine_name : Symbol) : StateMachine
      machine_for?(class_name, machine_name) ||
        raise UnknownStateMachineError.new(
          "There is no state machine with the name '#{machine_name}' defined in #{class_name}!")
    end

    # find-or-create the machine for the DSL opener
    def self.open_machine(class_name : String, machine_name : Symbol) : StateMachine
      register(class_name)
      machine = machine_for?(class_name, machine_name)
      unless machine
        machine = StateMachine.new(machine_name)
        @@entries[class_name].not_nil!.machines[machine_name] = machine
      end
      machine
    end

    private def self.walk_parent(class_name : String) : Entry?
      parent = @@entries[class_name]?.try(&.parent)
      parent ? (@@entries[parent]? || walk_parent(parent)) : nil
    end
  end
end
