# Oracle spec: the Crystal port must reproduce oracle/expected.yml
# exactly (captured from aasm 6.0.0 over plain Ruby objects). Same case
# IDs, no edits; values use the same \n/\t escape protocol.
#
# Mirrored 1:1 from oracle/cases.rb with the documented Crystal
# adaptations (see PLAN.md):
# - class-level `Klass.aasm(...)` → `Klass.aasm_base(...)` (the `aasm`
#   name is the declaration macro in Crystal);
# - callback procs receive (record, args) with the record typed as
#   AASM::Entity — blocks cast with `.as(MyClass)`;
# - error callbacks receive the exception as args[0];
# - `Parent.new.extra_event` (a Ruby NoMethodError) is mirrored through
#   the callback dispatch seam (also NoMethodError).

require "spec"
require "../src/aasm_cr"

EXPECTED = begin
  hash = {} of String => String
  File.read("#{__DIR__}/../oracle/expected.yml").each_line do |line|
    if line.includes?('\t')
      id, value = line.split('\t', 2)
      hash[id] = value.chomp
    end
  end
  hash
end

def escape(s) : String
  s = s.to_s
  s.gsub("\\", "\\\\\\\\").gsub("\n", "\\n").gsub("\t", "\\t").gsub("\r", "\\r")
end

def raising(&) : String
  yield
  "no_raise"
rescue e
  "raise:#{e.class.name}"
end

CASES = {} of String => Proc(String)

# --- fixtures ---------------------------------------------------------------

class Job
  include AASM

  aasm do
    state :sleeping, initial: true
    state :running
    state :done, display: "FINISHED"
    state :failed

    event :run do
      transitions from: :sleeping, to: :running
    end
    event :finish do
      transitions from: :running, to: :done
    end
    event :fail do
      transitions from: [:sleeping, :running], to: :failed
    end
    event :restart do
      transitions from: [:done, :failed], to: :sleeping
    end
  end
end

class GrandOrder
  include AASM
  property log = [] of String

  def rec(x : String)
    log << x
  end

  aasm do
    state :alpha, initial: true,
      before_exit: :sbe_a, exit: :se_a, after_exit: :sae_a
    state :beta,
      before_enter: :sbe_b, enter: :sen_b, after_enter: :sae_b

    # `ensure` is a Crystal keyword: options form instead of the DSL
    # block form (same semantics as the gem, see oracle/cases.rb)
    event :step, ensure: ->(rec : AASM::Entity, _args : Array(AASM::CbArg)) {
      rec.as(GrandOrder).rec "een"
    } do
      before { |rec, _args| rec.as(GrandOrder).rec "eb" }
      before_success { |rec, _args| rec.as(GrandOrder).rec "ebs" }
      success { |rec, _args| rec.as(GrandOrder).rec "es" }
      after { |rec, _args| rec.as(GrandOrder).rec "ea" }
      transitions from: :alpha, to: :beta do
        after { |rec, _args| rec.as(GrandOrder).rec "ta" }
        success { |rec, _args| rec.as(GrandOrder).rec "ts" }
      end
    end

    before_all_events { |rec, _args| rec.as(GrandOrder).rec "bae" }
    after_all_events { |rec, _args| rec.as(GrandOrder).rec "aae" }
    after_all_transitions { |rec, _args| rec.as(GrandOrder).rec "aat" }
    ensure_on_all_events { |rec, _args| rec.as(GrandOrder).rec "enoae" }
  end

  def sbe_a
    rec "sbe_a"
  end

  def se_a
    rec "se_a"
  end

  def sae_a
    rec "sae_a"
  end

  def sbe_b
    rec "sbe_b"
  end

  def sen_b
    rec "sen_b"
  end

  def sae_b
    rec "sae_b"
  end
end

class Guarded
  include AASM
  property switch : Bool | Nil

  def initialize(@switch : Bool | Nil = true)
  end

  aasm do
    state :idle, initial: true
    state :busy
    state :cool

    event :engage do
      transitions from: :idle, to: :busy, guard: :switch_on?
      transitions from: :idle, to: :cool, guard: :switch_off?
    end
  end

  def switch_on?
    @switch == true
  end

  def switch_off?
    @switch == false
  end
end

class TwoGuards
  include AASM

  aasm do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b, guard: [:first?, :second?]
    end
  end

  def first?
    false
  end

  def second?
    true
  end
end

class Unlessed
  include AASM
  property blocked : Bool

  def initialize(@blocked : Bool = false)
  end

  aasm do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b, unless: :blocked?
    end
  end

  def blocked?
    @blocked
  end
end

class EventGuard
  include AASM
  property allowed : Bool

  def initialize(@allowed : Bool = true)
  end

  def allowed? : Bool
    @allowed
  end

  aasm do
    state :a, initial: true
    state :b
    event :go, guard: :allowed? do
      transitions from: :a, to: :b
    end
  end
end

class IfGuard
  include AASM

  aasm do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b, if: :ok?
    end
  end

  def ok?
    false
  end
end

class ArgGuard
  include AASM

  aasm do
    state :a, initial: true
    state :b
    state :c
    event :go do
      transitions from: :a, to: :b,
        guard: ->(rec : AASM::Entity, args : Array(AASM::CbArg)) { args[0].as(Int32) > 10 }
      transitions from: :a, to: :c
    end
  end
end

class MultiTo
  include AASM

  aasm do
    state :a, initial: true
    state :b
    state :c
    event :go do
      transitions from: :a, to: [:b, :c]
    end
  end
end

class Resettable
  include AASM

  aasm do
    state :a, initial: true
    state :b
    event :to_b do
      transitions from: :a, to: :b
    end
    event :reset do
      transitions to: :a
    end
  end
end

class Silent
  include AASM

  aasm whiny_transitions: false do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :b, to: :a
    end
  end
end

class DoubleMachine
  include AASM

  aasm(:left) do
    state :one, initial: true
    state :two
    event :increment do
      transitions from: :one, to: :two
    end
  end

  aasm(:right) do
    state :alpha, initial: true
    state :beta
    event :promote do
      transitions from: :alpha, to: :beta
    end
  end
end

class Columned
  include AASM

  aasm column: :status do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b
    end
  end
end

class LateColumn
  include AASM

  aasm :late, column: :delayed do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b
    end
  end
end

class Parent
  include AASM

  aasm do
    state :base1, initial: true
    state :base2
    event :advance do
      transitions from: :base1, to: :base2
    end
  end
end

class Childish < Parent
  aasm do
    state :extra
    event :extra_event do
      transitions from: :base2, to: :extra
    end
  end
end

class GrandChild < Childish
end

class ProcInitial
  include AASM
  property start_state : Symbol

  def initialize(@start_state : Symbol = :first)
  end

  aasm do
    initial_state ->(rec : AASM::Entity) { rec.as(ProcInitial).start_state }
    state :first
    state :second
    event :switch do
      transitions from: :first, to: :second
    end
  end
end

class InitialDsl
  include AASM

  aasm do
    initial_state :second
    state :first
    state :second
  end
end

class Hooked
  include AASM
  property events_log = [] of Array(Symbol)

  def aasm_event_fired(event : Symbol, from : Symbol, to : Symbol) : Nil
    @events_log << [:fired, event, from, to]
  end

  def aasm_event_failed(event : Symbol, from : Symbol) : Nil
    @events_log << [:failed, event, from]
  end

  aasm whiny_transitions: false do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b
    end
  end
end

class ErrorSwa
  include AASM
  property log = [] of String

  aasm do
    state :a, initial: true
    state :b
    event :boom do
      transitions from: :a, to: :b do
        after { |rec, _args| raise RuntimeError.new("boom-after") }
      end
      error { |rec, args| rec.as(ErrorSwa).log << "err1:#{args[0].as(Exception).message}"; true }
    end
  end
end

# A DSL-block error callback is array-wrapped by the gem, so its invoke
# result is always truthy: even a falsy error callback swallows. Only an
# event with NO error callback re-raises.
class ErrorFalsy
  include AASM

  aasm do
    state :a, initial: true
    state :b
    event :boom do
      transitions from: :a, to: :b do
        after { |rec, _args| raise RuntimeError.new("boom-after") }
      end
      error { |_rec, _args| false }
    end
  end
end

class ErrorReraise
  include AASM

  aasm do
    state :a, initial: true
    state :b
    event :boom do
      transitions from: :a, to: :b do
        after { |rec, _args| raise RuntimeError.new("boom-after") }
      end
    end
  end
end

class ErrorGlobal
  include AASM
  property log = [] of String

  aasm do
    state :a, initial: true
    state :b
    event :boom do
      transitions from: :a, to: :b do
        after { |rec, _args| raise RuntimeError.new("boom-after") }
      end
    end
    error_on_all_events { |rec, args| rec.as(ErrorGlobal).log << "eoae:#{args[0].as(Exception).message}"; true }
  end
end

class OptCallbacks
  include AASM
  property log = [] of String

  def cb(tag : String)
    log << tag
  end

  aasm do
    state :a, initial: true
    state :b
    event :go, before: :b4, after: :af, success: :suc, before_success: :bsuc do
      transitions from: :a, to: :b, after: :t_after, success: :t_success
    end
  end

  def b4
    cb "eb"
  end

  def af
    cb "ea"
  end

  def suc
    cb "es"
  end

  def bsuc
    cb "ebs"
  end

  def t_after
    cb "ta"
  end

  def t_success
    cb "ts"
  end
end

class Namespaced
  include AASM

  aasm :status, namespace: :st do
    state :pending, initial: true
    state :shipped
    event :ship do
      transitions from: :pending, to: :shipped
    end
  end
end

class TrueNs
  include AASM

  aasm :vehicle, namespace: true do
    state :parked, initial: true
    state :driving
    event :drive do
      transitions from: :parked, to: :driving
    end
  end
end

class Overridden
  include AASM

  def sleeping? : String
    "custom"
  end

  aasm do
    state :sleeping, initial: true
    state :running
    event :run do
      transitions from: :sleeping, to: :running
    end
  end
end

class Empty
  include AASM

  aasm do
    state :a, initial: true
    event :noop do
    end
  end
end

class Legacy
  include AASM
  property? ot_called = false

  aasm do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b do
        on_transition :ot
      end
    end
  end

  def ot
    @ot_called = true
  end
end

# --- binding_event ---------------------------------------------------------------

class Bound
  include AASM

  aasm do
    state :a, initial: true
    state :b
    state :c
    event :first, binding_event: :second do
      transitions from: :a, to: :b
    end
    event :second do
      transitions from: :b, to: :c
    end
  end
end

# --- no_direct_assignment ---------------------------------------------------------

class NoAssign
  include AASM

  aasm no_direct_assignment: true do
    state :a, initial: true
    state :b
    event :go do
      transitions from: :a, to: :b
    end
  end
end

# --- timestamps ----------------------------------------------------------------------

class Ts
  include AASM
  # the port macro-generates the `state_at` properties when timestamps:
  # true is on; declaring them mirrors the Ruby fixture's attr_accessor
  property sleeping_at : Time? = nil
  property running_at : Time? = nil

  aasm timestamps: true do
    state :sleeping, initial: true
    state :running
    event :run do
      transitions from: :sleeping, to: :running
    end
  end
end

# --- basic state machine ------------------------------------------------------

CASES["job_initial"] = -> { Job.new.aasm.current_state.inspect }
CASES["job_initial_pred"] = -> { Job.new.sleeping?.to_s }
CASES["job_not_running"] = -> { Job.new.running?.to_s }
CASES["job_state_consts"] = -> { [Job::STATE_SLEEPING, Job::STATE_RUNNING, Job::STATE_DONE].inspect }
CASES["job_run"] = -> { Job.new.run.to_s }
CASES["job_run_bang"] = -> { Job.new.run!.to_s }
CASES["job_run_without_validation"] = -> { Job.new.run_without_validation!.to_s }
CASES["job_state_after_run"] = -> { j = Job.new; j.run; j.aasm.current_state.inspect }
CASES["job_chain"] = -> {
  j = Job.new
  j.run
  j.finish
  j.aasm.current_state.inspect
}
CASES["job_fail_from_running"] = -> {
  j = Job.new
  j.run
  j.fail
  j.aasm.current_state.inspect
}
CASES["job_restart"] = -> {
  j = Job.new
  j.run
  j.finish
  j.restart
  j.aasm.current_state.inspect
}
CASES["job_run_twice_raises"] = -> { raising { j = Job.new; j.run; j.run } }
CASES["job_run_twice_msg"] = -> {
  j = Job.new
  j.run
  begin
    j.run
    "no_raise"
  rescue e : AASM::InvalidTransition
    e.message.to_s
  end
}
CASES["job_run_twice_no_failures"] = -> {
  j = Job.new
  j.run
  begin
    j.run
    "no_raise"
  rescue e : AASM::InvalidTransition
    "[#{e.failures.join(", ")}]"
  end
}
CASES["job_may_run"] = -> { Job.new.may_run?.to_s }
CASES["job_may_run_after"] = -> { j = Job.new; j.run; j.may_run?.to_s }
CASES["job_may_run_to_state"] = -> { Job.new.may_run?(:running).to_s }
CASES["job_may_finish"] = -> { Job.new.may_finish?.to_s }
CASES["job_states"] = -> { Job.new.aasm.states.map(&.name).inspect }
CASES["job_states_class"] = -> { Job.aasm_base.states.map(&.name).inspect }
CASES["job_states_for_select"] = -> {
  "[#{Job.aasm_base.states_for_select.map { |t| "[\"#{t[0]}\", \"#{t[1]}\"]" }.join(", ")}]"
}
CASES["job_initial_class"] = -> { Job.aasm_base.initial_state.inspect }
CASES["job_attribute_name"] = -> { Job.aasm_base.attribute_name.inspect }
CASES["job_events_class"] = -> { Job.aasm_base.events.map(&.name).inspect }
CASES["job_events_instance"] = -> { Job.new.aasm.events.map(&.name).inspect }
CASES["job_human_state"] = -> { Job.new.aasm.human_state }
CASES["job_human_state_display"] = -> {
  j = Job.new
  j.run
  j.finish
  j.aasm.human_state
}
CASES["job_human_event_name"] = -> { raising { Job.aasm_base.human_event_name(:run) } }
CASES["job_from_states"] = -> { Job.aasm_base.from_states_for_state(:failed).inspect }
CASES["job_from_states_transition"] = -> {
  Job.aasm_base.from_states_for_state(:sleeping, transition: :restart).inspect
}
CASES["job_current_event_silent"] = -> { j = Job.new; j.run; ":#{j.aasm.current_event}" }
CASES["job_current_event_bang"] = -> { j = Job.new; j.run!; ":#{j.aasm.current_event}" }
CASES["job_event_to_s"] = -> { Job.aasm_base.events.first.to_s }
CASES["job_event_eq"] = -> {
  first = Job.aasm_base.events.first
  [(first == :run), (first == :finish)].inspect
}
CASES["job_state_eq"] = -> {
  running = Job.new.aasm.state_object_for_name(:running)
  [(running == :running), (running == :sleeping)].inspect
}
CASES["job_display_name"] = -> { Job.new.aasm.state_object_for_name(:done).display_name }
CASES["job_unknown_state_object"] = -> { raising { Job.new.aasm.state_object_for_name(:nope) } }

# --- the grand callback order ---------------------------------------------------

CASES["order_bang_log"] = -> {
  g = GrandOrder.new
  g.step!
  g.log.inspect
}
CASES["order_silent_log"] = -> {
  g = GrandOrder.new
  g.step
  g.log.inspect
}
CASES["order_bang_state"] = -> {
  g = GrandOrder.new
  g.step!
  g.aasm.current_state.inspect
}

# --- guards -----------------------------------------------------------------------

CASES["guard_takes_busy"] = -> {
  g = Guarded.new(true)
  g.engage
  g.aasm.current_state.inspect
}
CASES["guard_takes_cool"] = -> {
  g = Guarded.new(false)
  g.engage
  g.aasm.current_state.inspect
}
CASES["guard_may"] = -> { [Guarded.new(true).may_engage?, Guarded.new(false).may_engage?].inspect }
CASES["guard_fail_both"] = -> { raising { g = Guarded.new(nil); g.engage } }
CASES["guard_fail_both_msg"] = -> {
  g = Guarded.new(nil)
  begin
    g.engage
    "no_raise"
  rescue e : AASM::InvalidTransition
    e.message.to_s
  end
}
CASES["guard_failures_attr"] = -> {
  g = Guarded.new(nil)
  begin
    g.engage
    "no_raise"
  rescue e : AASM::InvalidTransition
    "[#{e.failures.join(", ")}]"
  end
}
CASES["guard_err_attrs"] = -> {
  g = Guarded.new(nil)
  begin
    g.engage
    "no_raise"
  rescue e : AASM::InvalidTransition
    "[:#{e.event_name}, :#{e.originating_state}]"
  end
}
CASES["guard_array_blocked"] = -> { raising { TwoGuards.new.go } }
CASES["guard_array_failures"] = -> {
  begin
    TwoGuards.new.go
    "no_raise"
  rescue e : AASM::InvalidTransition
    "[#{e.failures.join(", ")}]"
  end
}
CASES["unless_allowed"] = -> { Unlessed.new(false).go.to_s }
CASES["unless_blocked"] = -> { raising { Unlessed.new(true).go } }
CASES["unless_blocked_failures"] = -> {
  begin
    Unlessed.new(true).go
    "no_raise"
  rescue e : AASM::InvalidTransition
    "[#{e.failures.join(", ")}]"
  end
}
CASES["event_guard_allowed"] = -> {
  e = EventGuard.new(true)
  e.go
  e.aasm.current_state.inspect
}
CASES["event_guard_blocked"] = -> { raising { EventGuard.new(false).go } }
CASES["event_guard_may"] = -> {
  [EventGuard.new(true).may_go?, EventGuard.new(false).may_go?].inspect
}
CASES["if_guard_blocked"] = -> { raising { IfGuard.new.go } }

# --- guard + event args ------------------------------------------------------------

CASES["arg_guard_b"] = -> {
  a = ArgGuard.new
  a.go(15)
  a.aasm.current_state.inspect
}
CASES["arg_guard_c"] = -> {
  a = ArgGuard.new
  a.go(5)
  a.aasm.current_state.inspect
}
CASES["arg_guard_may"] = -> { [ArgGuard.new.may_go?(15), ArgGuard.new.may_go?(5)].inspect }

# --- to_state selection --------------------------------------------------------------

CASES["multi_to_default"] = -> {
  m = MultiTo.new
  m.go
  m.aasm.current_state.inspect
}
CASES["multi_to_pick_c"] = -> {
  m = MultiTo.new
  m.go(:c)
  m.aasm.current_state.inspect
}
CASES["multi_to_pick_b"] = -> {
  m = MultiTo.new
  m.go(:b)
  m.aasm.current_state.inspect
}
CASES["multi_to_invalid_arg"] = -> {
  m = MultiTo.new
  m.go(:zzz)
  m.aasm.current_state.inspect
}

# --- transitions from any state (no :from) ---------------------------------------------

CASES["any_from_b"] = -> {
  r = Resettable.new
  r.to_b
  r.reset
  r.aasm.current_state.inspect
}
CASES["any_may"] = -> {
  r = Resettable.new
  r.to_b
  r.may_reset?.to_s
}

# --- whiny_transitions --------------------------------------------------------------------

CASES["whiny_false_silent"] = -> { Silent.new.go.to_s }
CASES["whiny_false_bang"] = -> { Silent.new.go!.to_s }
CASES["whiny_false_state_unchanged"] = -> {
  s = Silent.new
  s.go
  s.aasm.current_state.inspect
}
CASES["whiny_false_may"] = -> { Silent.new.may_go?.to_s }
CASES["whiny_false_current_event"] = -> {
  s = Silent.new
  s.go
  ":#{s.aasm.current_event}"
}

# --- InstanceBase API ----------------------------------------------------------------------

CASES["inst_states_permitted"] = -> { Guarded.new(true).aasm.states(permitted: true).map(&.name).inspect }
CASES["inst_states_not_permitted"] = -> { Guarded.new(false).aasm.states(permitted: false).map(&.name).inspect }
CASES["inst_events_permitted"] = -> { Guarded.new(true).aasm.events(permitted: true).map(&.name).inspect }
CASES["inst_events_not_permitted"] = -> { Guarded.new(false).aasm.events(permitted: false).map(&.name).inspect }
CASES["inst_events_reject"] = -> { Job.new.aasm.events(reject: [:run, :finish]).map(&.name).inspect }
CASES["inst_events_from_state"] = -> { Job.new.aasm.events(state: :done).map(&.name).inspect }
CASES["inst_permitted_transitions"] = -> {
  t = Guarded.new(true).aasm.permitted_transitions
  "[#{t.map { |x| "{event: :#{x[:event]}, state: :#{x[:state]}}" }.join(", ")}]"
}
CASES["inst_fire"] = -> {
  j = Job.new
  j.aasm.fire(:run)
  j.aasm.current_state.inspect
}
CASES["inst_fire_bang"] = -> { Job.new.aasm.fire!(:run).to_s }
CASES["inst_fire_string"] = -> {
  j = Job.new
  j.aasm.fire("run")
  j.aasm.current_state.inspect
}
CASES["inst_fire_with_to_state"] = -> {
  m = MultiTo.new
  m.aasm.fire(:go, :c)
  m.aasm.current_state.inspect
}
CASES["inst_fire_unknown"] = -> { raising { Job.new.aasm.fire(:nope) } }
CASES["inst_fire_unknown_msg"] = -> {
  begin
    Job.new.aasm.fire(:nope)
    "no_raise"
  rescue e : AASM::UndefinedEvent
    e.message.to_s
  end
}
CASES["inst_fire_bang_unknown_msg"] = -> {
  begin
    Job.new.aasm.fire!(:nope)
    "no_raise"
  rescue e : AASM::UndefinedEvent
    e.message.to_s
  end
}
CASES["inst_may_fire_event"] = -> {
  j = Job.new
  [j.aasm.may_fire_event?(:run), j.aasm.may_fire_event?(:finish)].inspect
}
CASES["inst_fire_unknown_event_method"] = -> { raising { MultiTo.new.aasm.fire(:nonexistent) } }

# --- multiple state machines --------------------------------------------------------------------

CASES["multi_left_initial"] = -> { DoubleMachine.new.aasm(:left).current_state.inspect }
CASES["multi_right_initial"] = -> { DoubleMachine.new.aasm(:right).current_state.inspect }
CASES["multi_left_fire"] = -> {
  d = DoubleMachine.new
  d.aasm(:left).fire(:increment)
  d.aasm(:left).current_state.inspect
}
CASES["multi_promote_direct"] = -> {
  d = DoubleMachine.new
  d.promote
  d.aasm(:right).current_state.inspect
}
CASES["multi_left_attribute"] = -> { DoubleMachine.aasm_base(:left).attribute_name.inspect }
CASES["multi_right_attribute"] = -> { DoubleMachine.aasm_base(:right).attribute_name.inspect }
CASES["multi_class_states"] = -> { DoubleMachine.aasm_base(:left).states.map(&.name).inspect }
CASES["multi_class_events"] = -> { DoubleMachine.aasm_base(:right).events.map(&.name).inspect }
CASES["multi_unknown_machine"] = -> { raising { DoubleMachine.new.aasm(:middle) } }
CASES["multi_unknown_machine_msg"] = -> {
  begin
    DoubleMachine.new.aasm(:middle)
    "no_raise"
  rescue e : AASM::UnknownStateMachineError
    e.message.to_s
  end
}
CASES["multi_left_events_permitted"] = -> {
  DoubleMachine.new.aasm(:left).events(permitted: true).map(&.name).inspect
}
CASES["multi_machines_isolated"] = -> {
  d = DoubleMachine.new
  d.aasm(:left).fire(:increment)
  [d.aasm(:left).current_state, d.aasm(:right).current_state].inspect
}

# --- column / attribute_name ----------------------------------------------------------------------

CASES["column_default_machine"] = -> { Columned.aasm_base.attribute_name.inspect }
CASES["column_named_machine"] = -> { LateColumn.aasm_base(:late).attribute_name.inspect }
CASES["column_run"] = -> {
  c = Columned.new
  c.go
  c.aasm.current_state.inspect
}

# --- inheritance ------------------------------------------------------------------------------------

CASES["inherit_initial"] = -> { Childish.new.aasm.current_state.inspect }
CASES["inherit_fire"] = -> {
  c = Childish.new
  c.advance
  c.aasm.current_state.inspect
}
CASES["inherit_extra"] = -> {
  c = Childish.new
  c.advance
  c.extra_event
  c.aasm.current_state.inspect
}
CASES["inherit_parent_states"] = -> { Parent.aasm_base.states.map(&.name).inspect }
CASES["inherit_child_states"] = -> { Childish.aasm_base.states.map(&.name).inspect }
# Ruby raises NoMethodError for an undefined method; in Crystal this is
# a compile error, so the case mirrors it through the callback dispatch
# seam (same exception class).
CASES["inherit_parent_extra_raises"] = -> {
  raising { Parent.new.__aasm_dispatch(:extra_event, [] of AASM::CbArg) }
}
CASES["inherit_grandchild"] = -> {
  g = GrandChild.new
  g.advance
  g.extra_event
  g.aasm.current_state.inspect
}
CASES["inherit_grandchild_states"] = -> { GrandChild.aasm_base.states.map(&.name).inspect }

# --- initial_state --------------------------------------------------------------------------------

CASES["initial_proc_first"] = -> { ProcInitial.new(:first).aasm.current_state.inspect }
CASES["initial_proc_second"] = -> { ProcInitial.new(:second).aasm.current_state.inspect }
CASES["initial_proc_switch"] = -> {
  p = ProcInitial.new(:first)
  p.switch
  p.aasm.current_state.inspect
}
CASES["initial_dsl_state"] = -> { InitialDsl.new.aasm.current_state.inspect }

# --- aasm_event_fired / aasm_event_failed hooks ---------------------------------------------------

CASES["hook_fired"] = -> {
  h = Hooked.new
  h.go
  h.events_log.inspect
}
CASES["hook_fired_then_failed"] = -> {
  h = Hooked.new
  h.go
  h.go
  h.events_log.inspect
}

# --- error callbacks ---------------------------------------------------------------------------------

CASES["error_swallow"] = -> {
  e = ErrorSwa.new
  "[#{e.boom}, #{e.log.inspect}]"
}
CASES["error_swallow_state"] = -> { ErrorSwa.new.aasm.current_state.inspect }
CASES["error_falsy_still_swallows"] = -> { ErrorFalsy.new.boom.to_s }
CASES["error_reraise"] = -> { raising { ErrorReraise.new.boom } }
CASES["error_reraise_msg"] = -> {
  begin
    ErrorReraise.new.boom
    "no_raise"
  rescue e : RuntimeError
    e.message.to_s
  end
}
CASES["error_global"] = -> {
  e = ErrorGlobal.new
  "[#{e.boom}, #{e.log.inspect}]"
}

# --- callbacks via event/transition options -------------------------------------------------------------

CASES["opt_bang_log"] = -> {
  o = OptCallbacks.new
  o.go!
  o.log.inspect
}
CASES["opt_silent_log"] = -> {
  o = OptCallbacks.new
  o.go
  o.log.inspect
}

# --- namespace ----------------------------------------------------------------------------------------------

CASES["ns_state_pred"] = -> { Namespaced.new.st_pending?.to_s }
CASES["ns_event_method"] = -> {
  n = Namespaced.new
  n.ship_st
  n.st_shipped?.to_s
}
CASES["ns_event_bang"] = -> {
  n = Namespaced.new
  n.ship_st!
  n.st_shipped?.to_s
}
CASES["ns_may"] = -> { Namespaced.new.may_ship_st?.to_s }
CASES["ns_const"] = -> { Namespaced::STATE_ST_PENDING.inspect }
CASES["ns_class_states"] = -> { Namespaced.aasm_base(:status).states.map(&.name).inspect }
CASES["ns_human_state"] = -> { Namespaced.new.aasm(:status).human_state }
CASES["ns_states_for_select"] = -> {
  "[#{Namespaced.aasm_base(:status).states_for_select.map { |t| "[\"#{t[0]}\", \"#{t[1]}\"]" }.join(", ")}]"
}
CASES["ns_events_permitted"] = -> {
  Namespaced.new.aasm(:status).events(permitted: true).map(&.name).inspect
}
CASES["true_ns_state"] = -> { TrueNs.new.vehicle_parked?.to_s }
CASES["true_ns_event"] = -> {
  t = TrueNs.new
  t.drive_vehicle
  t.vehicle_driving?.to_s
}
CASES["true_ns_const"] = -> { TrueNs::STATE_VEHICLE_PARKED.inspect }

# --- method overriding (Ruby warns, still replaces) --------------------------------------------------------

CASES["override_replaced"] = -> { Overridden.new.sleeping?.to_s }
CASES["override_run"] = -> {
  o = Overridden.new
  o.run
  o.sleeping?.to_s
}

# --- event without transitions -----------------------------------------------------------------------------

CASES["empty_event_may"] = -> { Empty.new.may_noop?.to_s }
CASES["empty_event_raises"] = -> { raising { Empty.new.noop } }
CASES["empty_event_msg"] = -> {
  begin
    Empty.new.noop
    "no_raise"
  rescue e : AASM::InvalidTransition
    e.message.to_s
  end
}

# --- legacy :on_transition -----------------------------------------------------------------------------------

CASES["on_transition_legacy"] = -> {
  l = Legacy.new
  l.go
  l.ot_called?.to_s
}

EXPECTED.each do |id, expected|
  it id do
    escape(CASES[id].call).should eq expected
  end
end

# --- binding_event ------------------------------------------------------------------

CASES["binding_bang_state"] = -> {
  b = Bound.new
  b.first!
  b.aasm.current_state.inspect
}
CASES["binding_silent_state"] = -> {
  b = Bound.new
  b.first
  b.aasm.current_state.inspect
}
CASES["binding_may_first"] = -> { Bound.new.may_first?.to_s }
CASES["binding_second_after_first"] = -> {
  b = Bound.new
  b.first!
  b.may_second?.to_s
}

# --- no_direct_assignment --------------------------------------------------------------

CASES["noassign_raises"] = -> { raising { NoAssign.new.aasm_state = :b } }
CASES["noassign_msg"] = -> {
  begin
    NoAssign.new.aasm_state = :b
    "no_raise"
  rescue e : AASM::NoDirectAssignmentError
    e.message.to_s
  end
}
CASES["noassign_event_still_works"] = -> {
  n = NoAssign.new
  n.go
  n.aasm.current_state.inspect
}

# --- timestamps ------------------------------------------------------------------------

CASES["ts_running_set"] = -> {
  t = Ts.new
  t.run
  t.running_at.not_nil!.class.name
}
CASES["ts_sleeping_nil"] = -> {
  t = Ts.new
  t.run
  t.sleeping_at.inspect
}
CASES["ts_bang_sets"] = -> {
  t = Ts.new
  t.run!
  t.running_at.nil?.to_s
}
