# aasm_cr — 1:1 port of the aasm gem 6.0.0 core DSL to Crystal
# (github.com/aasm/aasm), verified against the original with the oracle
# suite in oracle/ (see PLAN.md).
#
# Usage (mirrors the Ruby API):
#
#   class Job
#     include AASM
#
#     aasm do
#       state :sleeping, initial: true
#       state :running
#
#       event :run do
#         transitions from: :sleeping, to: :running
#       end
#     end
#   end
#
#   job = Job.new
#   job.may_run?  # => true
#   job.run!      # => true
#
# Architecture (see PLAN.md for the documented deviations):
# - `include AASM` installs the instance layer (AASM::Entity), the DSL
#   class methods (AASM::ClassMethods) and registers the class in the
#   runtime store; `macro inherited` clones machines into subclasses.
# - `aasm do ... end` is a macro: it walks the block AST to generate the
#   `state?`/`may_event?`/`event`/`event!` methods + STATE_ constants,
#   then pastes the block body into the class body so the DSL class
#   methods run at program start, registering states/events/transitions
#   into AASM::StateMachineStore (keyed by class name).
# - `Klass.aasm(name)` (class level) and `obj.aasm(name)` (instance
#   level) are the runtime access points.
# - Callback dispatch: Ruby invokes callbacks by Symbol/String via
#   send; Crystal has no runtime send, so `macro finished` generates a
#   `__aasm_dispatch` case over the dispatchable methods of every
#   AASM-including class (the cancancan.cr/action_pack.cr pattern).
#   fire/fire! with String event names dispatch through a generated
#   `__aasm_event_call` (no String#to_sym in Crystal).

require "./aasm/types"
require "./aasm/errors"
require "./aasm/configuration"
require "./aasm/state_machine"
require "./aasm/core/state"
require "./aasm/core/invoker"
require "./aasm/core/transition"
require "./aasm/core/event"
require "./aasm/instance_base"
require "./aasm/base"
require "./aasm/dsl"
require "./aasm/entity"

module AASM
  VERSION = "6.0.0"

  # Compile-time registries filled by the macros below and consumed by
  # `macro finished` at the end of the program.
  DISPATCH_CLASSES = [] of Nil # TypeNodes of every AASM class (incl. subclasses)
  EVENT_ENTRIES    = [] of Nil # {class name, machine, method name, event name}

  # Argument restrictions a dispatched callback method may declare
  # (anything else makes the method non-dispatchable).
  DISPATCH_WHITELIST = ["", "Symbol", "String", "Int32", "Int64", "Float64",
                        "Bool", "Nil", "Exception", "CbArg", "Arg",
                        "AASM::CbArg", "AASM::Arg"]

  macro included
    {% AASM::DISPATCH_CLASSES << @type %}
    include AASM::Entity
    extend AASM::ClassMethods
    AASM::StateMachineStore.register({{ @type.stringify }})
    macro inherited
      \{% AASM::DISPATCH_CLASSES << @type %}
      AASM::StateMachineStore.register_inherited(\{{ @type.stringify }}, \{{ @type.superclass.stringify }})
    end
  end

  # The entry point for all state and event definitions. Usage:
  #
  #   aasm do ... end                     # default machine
  #   aasm :publisher do ... end          # named machine
  #   aasm column: :status, ... do ... end
  #   aasm :status, namespace: :st do ... end
  #   aasm whiny_transitions: false do ... end
  macro aasm(*args, **opts, &block)
    {% if block.is_a?(Nop) %}
      {{ raise "'aasm' is the DSL declaration macro in this port (aasm do ... end). " \
               "For the class-level runtime accessor (Ruby's Klass.aasm(name)) use Klass.aasm_base(name) — " \
               "the plain name is reserved for declarations (see README: deviations)." }}
    {% end %}
    {% mname = "default".id %}
    {% if args[0].is_a?(SymbolLiteral) || args[0].is_a?(StringLiteral) %}
      {% mname = args[0].id %}
    {% end %}

    # named options (column, whiny_transitions, namespace, ...)
    {% options = nil %}
    {% if opts.is_a?(NamedTupleLiteral) && opts.keys.size > 0 %}
      {% options = opts %}
    {% end %}

    # with_klass cannot work in this architecture (the DSL class is
    # fixed at compile time) — fail loudly instead of ignoring it
    {% if options && options.keys.map(&.stringify).includes?("with_klass") %}
      {{ raise "the aasm `with_klass` option is not supported by this port " \
               "(the DSL methods are fixed class methods; see README deviations)" }}
    {% end %}

    # namespace (mangles generated method/constant names)
    {% ns = nil %}
    {% if options && options.keys.map(&.stringify).includes?("namespace") %}
      {% nsv = options[:namespace] %}
      {% ns = nsv.is_a?(BoolLiteral) ? mname : nsv.id %}
    {% end %}
    {% ns_prefix = ns ? ns.stringify + "_" : "" %}
    {% ns_suffix = ns ? "_" + ns.stringify : "" %}

    # collect state/event names from the top-level calls of the block
    {% states = [] of Symbol %}
    {% events = [] of Symbol %}
    {% body = block.body %}
    {% exprs = body.is_a?(Expressions) ? body.expressions : [body] %}
    {% for expr in exprs %}
      {% if expr.is_a?(Call) && (expr.name == "state" || expr.name == "event") %}
        {% for a in expr.args %}
          {% if a.is_a?(SymbolLiteral) %}
            {% (expr.name == "state" ? states : events) << a.id %}
          {% end %}
        {% end %}
      {% end %}
    {% end %}

    {% for s in states %}
      {% const_name = ns ? "STATE_" + ns.stringify.upcase + "_" + s.stringify.upcase : "STATE_" + s.stringify.upcase %}
      {{ const_name.id }} = :{{ s }}
      def {{ (ns_prefix + s.stringify).id }}? : Bool
        aasm(:{{ mname }}).current_state == :{{ s }}
      end
    {% end %}

    {% for ev in events %}
      {% mangled = (ev.stringify + ns_suffix).id %}
      {% ev_bang = (ev.stringify + "!").id %}
      {% AASM::EVENT_ENTRIES << {@type.stringify, mname.stringify, mangled.stringify, ev.stringify} %}

      def may_{{ mangled }}?(*args) : Bool
        aasm(:{{ mname }}).may_fire_event?(:{{ ev }}, AASM.build_args(args))
      end

      def {{ mangled }}(*args) : Bool
        aasm(:{{ mname }}).current_event = :{{ ev }}
        __aasm_fire_event(:{{ mname }}, :{{ ev }}, false, AASM.build_args(args))
      end

      def {{ mangled }}(*args, &block : Proc(Nil)) : Bool
        aasm(:{{ mname }}).current_event = :{{ ev }}
        __aasm_fire_event(:{{ mname }}, :{{ ev }}, false, AASM.build_args(args), block)
      end

      def {{ mangled }}!(*args) : Bool
        aasm(:{{ mname }}).current_event = :{{ ev_bang }}
        __aasm_fire_event(:{{ mname }}, :{{ ev }}, true, AASM.build_args(args))
      end

      def {{ mangled }}!(*args, &block : Proc(Nil)) : Bool
        aasm(:{{ mname }}).current_event = :{{ ev_bang }}
        __aasm_fire_event(:{{ mname }}, :{{ ev }}, true, AASM.build_args(args), block)
      end

      # plain persistence: skip_validation only matters for AR saves
      def {{ mangled }}_without_validation!(*args) : Bool
        aasm(:{{ mname }}).current_event = :{{ ev_bang }}
        __aasm_fire_event(:{{ mname }}, :{{ ev }}, true, AASM.build_args(args))
      end
    {% end %}

    # class-level runtime accessor (the Ruby `Klass.aasm(name)` — the
    # name `aasm` itself is taken by this declaration macro in Crystal,
    # documented deviation; `self.name` keeps it correct in subclasses)
    def self.aasm_base(machine : Symbol = :default) : AASM::Base
      AASM::Base.fetch(self.name, machine)
    end

    # no_direct_assignment: generate the guarded column writer (the gem's
    # setup_no_direct_assignment). The port only defines the writer when
    # the option is on — plain persistence has no column writer to guard
    # otherwise.
    {% column_name = nil %}
    {% if options && options.keys.map(&.stringify).includes?("column") %}
      {% column_name = options[:column].id %}
    {% else %}
      {% column_name = mname == "default" ? "aasm_state".id : mname %}
    {% end %}
    {% if options && options.keys.map(&.stringify).includes?("no_direct_assignment") && options[:no_direct_assignment] %}
      def {{ column_name }}=(value)
        raise AASM::NoDirectAssignmentError.new("direct assignment of AASM column has been disabled (see AASM configuration for this class)")
      end
    {% end %}

    # registration + DSL run at program start (class-body context)
    aasm_open_dsl({{ @type.stringify }}, :{{ mname }})
    {% if options %}
      {% if options.keys.map(&.stringify).includes?("column") %}
        AASM::Dsl.current.not_nil!.set_column({{ options[:column] }})
      {% end %}
      {% if options.keys.map(&.stringify).includes?("whiny_transitions") %}
        AASM::Dsl.current.not_nil!.set_whiny_transitions({{ options[:whiny_transitions] }})
      {% end %}
      {% if options.keys.map(&.stringify).includes?("namespace") %}
        AASM::Dsl.current.not_nil!.set_namespace({{ options[:namespace] }})
      {% end %}
    {% end %}
    {% if options && options.keys.map(&.stringify).includes?("timestamps") && options[:timestamps] %}
      # timestamps: declare the `state_at` properties (Ruby requires the
      # user's attr_accessor and skips silently when absent — the port
      # generates them) and the per-state writer, then register the
      # after_all_transitions callback
      {% for s in states %}
        property {{ (s.stringify + "_at").id }} : Time? = nil
      {% end %}
      def __aasm_apply_timestamp(state : Symbol) : Nil
        case state
        {% for s in states %}
        when :{{ s }} then @{{ (s.stringify + "_at").id }} = Time.local
        {% end %}
        end
      end
      AASM::Dsl.current.not_nil!.enable_timestamps(:{{ mname }})
    {% end %}
    {{ block.body }}
    AASM::Dsl.close
  end
end

# End-of-program codegen:
# - __aasm_dispatch: Symbol/String callback dispatch over the
#   dispatchable methods of every AASM class (own methods first, then
#   ancestors'; a method is dispatchable when every argument is
#   unrestricted or restricted to a CbArg member, with no default
#   values; splats supported). Missing callback methods raise
#   NoMethodError, like the gem's LiteralInvoker.
# - __aasm_event_call: (machine, event-name) -> event method call, for
#   aasm.fire/fire! with Symbol or String names.
macro finished
  {% for k in AASM::DISPATCH_CLASSES %}
    {% dispatch_calls = [] of Nil %}   # {name-string, call-string}
    {% seen = [] of String %}
    {% for m in k.methods %}
      {% unless seen.includes?(m.name.stringify) %}
        {% seen << m.name.stringify %}
        {% call_str = nil %}
        {% ok = !m.name.stringify.includes?("@") %}
        {% if ok && (m.block_arg.stringify != "" || m.body.stringify.includes?("yield")) %}
          # methods that REQUIRE a block (e.g. AR `with_lock(&block)`)
          # cannot be dispatched blockless — excluded like splats.
          # block_arg is exposed by TypeNode#methods only for var-style
          # defs (body calls block.call) or restricted args; yield-style
          # defs drop it — caught by the body-text scan. Over-filtering
          # (body merely mentioning "yield") costs name-dispatch only;
          # a miss breaks the whole build (see PLAN.md).
          {% ok = false %}
        {% end %}
        {% if ok %}
          {% if m.splat_index %}
            # splat callbacks are not dispatchable (Crystal cannot splat
            # a runtime Array into *params) — documented deviation
            {% ok = false %}
          {% else %}
            {% parts = [] of String %}
            {% for i in 0...m.args.size %}
              {% if ok %}
                {% arg = m.args[i] %}
                {% if arg.default_value.stringify != "" %}
                  {% ok = false %}
                {% else %}
                  {% r = arg.restriction.stringify %}
                  {% if r != "" && AASM::DISPATCH_WHITELIST.includes?(r) %}
                    {% parts << "args[#{i}].as(" + r + ")" %}
                  {% else %}
                    # unrestricted or non-whitelisted: the call cannot
                    # be guaranteed to type-check (see PLAN.md)
                    {% ok = false %}
                  {% end %}
                {% end %}
              {% end %}
            {% end %}
            {% if ok %}
              {% call_str = "self." + m.name.stringify + "(" + parts.join(", ") + ")" %}
            {% end %}
          {% end %}
        {% end %}
        {% if call_str %}
          {% dispatch_calls << {m.name.stringify, call_str} %}
        {% end %}
      {% end %}
    {% end %}
    {% for a in k.ancestors %}
      # skip stdlib core types (Object/Reference define block-taking
      # and operator methods that cannot be safely dispatched)
      {% unless ["Object", "Reference", "Value"].includes?(a.stringify) %}
      {% for m in a.methods %}
        {% unless seen.includes?(m.name.stringify) %}
          {% seen << m.name.stringify %}
          {% call_str = nil %}
          {% ok = !m.name.stringify.includes?("@") %}
          {% if ok && (m.block_arg.stringify != "" || m.body.stringify.includes?("yield")) %}
            # block-requiring methods — excluded like splats (see the
            # own-methods loop above and PLAN.md for the detection)
            {% ok = false %}
          {% end %}
          {% if ok %}
            {% if m.splat_index %}
              # splat callbacks are not dispatchable (Crystal has no
              # Array#splat into *params) — documented deviation
              {% ok = false %}
            {% else %}
              {% parts = [] of String %}
              {% for i in 0...m.args.size %}
                {% if ok %}
                  {% arg = m.args[i] %}
                  {% if arg.default_value.stringify != "" %}
                    {% ok = false %}
                  {% else %}
                    {% r = arg.restriction.stringify %}
                    {% if r != "" && AASM::DISPATCH_WHITELIST.includes?(r) %}
                      {% parts << "args[#{i}].as(" + r + ")" %}
                    {% else %}
                      # unrestricted or non-whitelisted: the call cannot
                      # be guaranteed to type-check (see PLAN.md)
                      {% ok = false %}
                    {% end %}
                  {% end %}
                {% end %}
              {% end %}
              {% if ok %}
                {% call_str = "self." + m.name.stringify + "(" + parts.join(", ") + ")" %}
              {% end %}
            {% end %}
          {% end %}
          {% if call_str %}
            {% dispatch_calls << {m.name.stringify, call_str} %}
          {% end %}
        {% end %}
      {% end %}
      {% end %}
    {% end %}

    {% event_entries = [] of Nil %}
    {% for e in AASM::EVENT_ENTRIES %}
      {% if e[0] == k.stringify %}
        {% event_entries << e %}
      {% end %}
    {% end %}

    class ::{{ k.stringify.id }}
      def __aasm_dispatch(name : Symbol | String, args : Array(AASM::CbArg)) : Bool
        case name.to_s
        {% for call in dispatch_calls %}
        when {{ call[0] }} then __aasm_cb_result({{ call[1].id }})
        {% end %}
        else
          raise NoMethodError.new("undefined method '#{name}' for #{self.class.name}")
        end
      end

      def __aasm_event_call(machine : Symbol, name : String, bang : Bool,
                            args : Array(AASM::CbArg)) : Bool
        case {machine, name}
        {% for e in event_entries %}
        when { :{{ e[1].id }}, {{ e[2] }} }
          if bang
            aasm(:{{ e[1].id }}).current_event = :{{ e[3].id }}!
            __aasm_fire_event(:{{ e[1].id }}, :{{ e[3].id }}, true, args)
          else
            aasm(:{{ e[1].id }}).current_event = :{{ e[3].id }}
            __aasm_fire_event(:{{ e[1].id }}, :{{ e[3].id }}, false, args)
          end
        {% end %}
        else
          raise AASM::UndefinedEvent.new("Event :#{name}#{bang ? "!" : ""} doesn't exist")
        end
      end
    end
  {% end %}
end
