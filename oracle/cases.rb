# Oracle cases for aasm 6.0.0 (core DSL + plain persistence; the
# ActiveRecord/Mongoid/... persistence layers are ORM-specific and out
# of scope).
#
# Run against the ORIGINAL gem (vendored under oracle/src):
#   ruby oracle/cases.rb > oracle/expected.yml
#
# Each line: "<case_id>\t<value>" (control chars escaped). Mirrored 1:1
# in spec/oracle_spec.cr. Cases mirror the gem's spec/unit suite
# semantics (basic/event/state/transition/callback/guard/multiple
# machines/inheritance).

$LOAD_PATH.unshift(File.expand_path("src/concurrent-ruby-1.3.8/lib/concurrent-ruby", __dir__))
$LOAD_PATH.unshift(File.expand_path("src/lib", __dir__))
require "aasm"

def render(v)
  s = v.is_a?(String) ? v : v.inspect
  s.gsub("\\", "\\\\\\\\").gsub("\n", "\\n").gsub("\t", "\\t").gsub("\r", "\\r")
end

def case_run(id)
  puts "#{id}\t#{render(yield)}"
rescue StandardError => e
  puts "#{id}\traise:#{e.class.name}"
end

# --- fixtures -------------------------------------------------------------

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
  attr_accessor :log
  def initialize
    @log = []
  end
  def rec(x)
    @log << x
  end

  aasm do
    state :alpha, initial: true,
      before_exit: :sbe_a, exit: :se_a, after_exit: :sae_a
    state :beta,
      before_enter: :sbe_b, enter: :sen_b, after_enter: :sae_b

    # `ensure` is a Ruby keyword: the block DSL form needs `self.ensure`,
    # so this case exercises the options form instead (same semantics).
    # Callback procs are instance_exec'd on the record (self-style).
    event :step, ensure: -> { rec "een" } do
      before { rec "eb" }
      before_success { rec "ebs" }
      success { rec "es" }
      after { rec "ea" }
      transitions from: :alpha, to: :beta do
        after { rec "ta" }
        success { rec "ts" }
      end
    end

    before_all_events { rec "bae" }
    after_all_events { rec "aae" }
    after_all_transitions { rec "aat" }
    ensure_on_all_events { rec "enoae" }
  end

  def sbe_a; rec "sbe_a"; end
  def se_a;  rec "se_a";  end
  def sae_a; rec "sae_a"; end
  def sbe_b; rec "sbe_b"; end
  def sen_b; rec "sen_b"; end
  def sae_b; rec "sae_b"; end
end

class Guarded
  include AASM
  attr_accessor :switch
  def initialize(switch = true)
    @switch = switch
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
  attr_accessor :blocked
  def initialize(blocked = false)
    @blocked = blocked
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
  attr_accessor :allowed
  def initialize(allowed = true)
    @allowed = allowed
  end

  aasm do
    state :a, initial: true
    state :b
    event :go, guard: :allowed? do
      transitions from: :a, to: :b
    end
  end

  def allowed?
    @allowed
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
      transitions from: :a, to: :b, guard: ->(x) { x > 10 }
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

class GrandChild < Childish; end

class ProcInitial
  include AASM
  attr_accessor :start_state
  def initialize(start_state = :first)
    @start_state = start_state
  end

  aasm do
    initial_state ->(obj) { obj.start_state }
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
  attr_accessor :events_log
  def initialize
    @events_log = []
  end
  def aasm_event_fired(event, from, to)
    @events_log << [:fired, event, from, to]
  end
  def aasm_event_failed(event, from)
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
  attr_accessor :log
  def initialize
    @log = []
  end

  aasm do
    state :a, initial: true
    state :b
    event :boom do
      transitions from: :a, to: :b do
        after { raise "boom-after" }
      end
      error { |e| log << "err1:#{e.message}"; true }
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
        after { raise "boom-after" }
      end
      error { |_e| false }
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
        after { raise "boom-after" }
      end
    end
  end
end

class ErrorGlobal
  include AASM
  attr_accessor :log
  def initialize
    @log = []
  end

  aasm do
    state :a, initial: true
    state :b
    event :boom do
      transitions from: :a, to: :b do
        after { raise "boom-after" }
      end
    end
    error_on_all_events { |e| log << "eoae:#{e.message}"; true }
  end
end

class OptCallbacks
  include AASM
  attr_accessor :log
  def initialize
    @log = []
  end
  def cb(tag)
    @log << tag
  end

  aasm do
    state :a, initial: true
    state :b
    event :go, before: :b4, after: :af, success: :suc, before_success: :bsuc do
      transitions from: :a, to: :b, after: :t_after, success: :t_success
    end
  end

  def b4; cb "eb"; end
  def af; cb "ea"; end
  def suc; cb "es"; end
  def bsuc; cb "ebs"; end
  def t_after; cb "ta"; end
  def t_success; cb "ts"; end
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
  def sleeping?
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
  attr_accessor :ot_called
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

# --- basic state machine ----------------------------------------------------

case_run("job_initial")               { Job.new.aasm.current_state }
case_run("job_initial_pred")          { Job.new.sleeping? }
case_run("job_not_running")           { Job.new.running? }
case_run("job_state_consts")          { [Job::STATE_SLEEPING, Job::STATE_RUNNING, Job::STATE_DONE] }
case_run("job_run")                   { Job.new.run }
case_run("job_run_bang")              { Job.new.run! }
case_run("job_run_without_validation") { Job.new.run_without_validation! }
case_run("job_state_after_run")       { j = Job.new; j.run; j.aasm.current_state }
case_run("job_chain") do
  j = Job.new
  j.run
  j.finish
  j.aasm.current_state
end
case_run("job_fail_from_running") do
  j = Job.new
  j.run
  j.fail
  j.aasm.current_state
end
case_run("job_restart") do
  j = Job.new
  j.run
  j.finish
  j.restart
  j.aasm.current_state
end
case_run("job_run_twice_raises")      { j = Job.new; j.run; j.run }
case_run("job_run_twice_msg") do
  j = Job.new
  j.run
  begin
    j.run
  rescue AASM::InvalidTransition => e
    e.message
  end
end
case_run("job_run_twice_no_failures") do
  j = Job.new
  j.run
  begin
    j.run
  rescue AASM::InvalidTransition => e
    e.failures.inspect
  end
end
case_run("job_may_run")               { Job.new.may_run? }
case_run("job_may_run_after")         { j = Job.new; j.run; j.may_run? }
case_run("job_may_run_to_state")      { Job.new.may_run?(:running) }
case_run("job_may_finish")            { Job.new.may_finish? }
case_run("job_states")                { Job.new.aasm.states.map(&:name) }
case_run("job_states_class")          { Job.aasm.states.map(&:name) }
case_run("job_states_for_select")     { Job.aasm.states_for_select }
case_run("job_initial_class")         { Job.aasm.initial_state }
case_run("job_attribute_name")        { Job.aasm.attribute_name }
case_run("job_events_class")          { Job.aasm.events.map(&:name) }
case_run("job_events_instance")       { Job.new.aasm.events.map(&:name) }
case_run("job_human_state")           { Job.new.aasm.human_state }
case_run("job_human_state_display") do
  j = Job.new
  j.run
  j.finish
  j.aasm.human_state
end
case_run("job_human_event_name")      { Job.aasm.human_event_name(:run) }
case_run("job_from_states")           { Job.aasm.from_states_for_state(:failed) }
case_run("job_from_states_transition") { Job.aasm.from_states_for_state(:sleeping, transition: :restart) }
case_run("job_current_event_silent")  { j = Job.new; j.run; j.aasm.current_event }
case_run("job_current_event_bang")    { j = Job.new; j.run!; j.aasm.current_event }
case_run("job_event_to_s")            { Job.aasm.events.first.to_s }
case_run("job_event_eq")              { [Job.aasm.events.first == :run, Job.aasm.events.first == :finish] }
case_run("job_state_eq") do
  [Job.new.aasm.state_object_for_name(:running) == :running,
   Job.new.aasm.state_object_for_name(:running) == :sleeping]
end
case_run("job_display_name")          { Job.new.aasm.state_object_for_name(:done).display_name }
case_run("job_unknown_state_object")  { Job.new.aasm.state_object_for_name(:nope) }

# --- the grand callback order -------------------------------------------------

case_run("order_bang_log") do
  g = GrandOrder.new
  g.step!
  g.log
end
case_run("order_silent_log") do
  g = GrandOrder.new
  g.step
  g.log
end
case_run("order_bang_state") do
  g = GrandOrder.new
  g.step!
  g.aasm.current_state
end

# --- guards ---------------------------------------------------------------------

case_run("guard_takes_busy") do
  g = Guarded.new(true)
  g.engage
  g.aasm.current_state
end
case_run("guard_takes_cool") do
  g = Guarded.new(false)
  g.engage
  g.aasm.current_state
end
case_run("guard_may") do
  [Guarded.new(true).may_engage?, Guarded.new(false).may_engage?]
end
case_run("guard_fail_both") do
  g = Guarded.new(nil)
  g.engage
end
case_run("guard_fail_both_msg") do
  g = Guarded.new(nil)
  begin
    g.engage
  rescue AASM::InvalidTransition => e
    e.message
  end
end
case_run("guard_failures_attr") do
  g = Guarded.new(nil)
  begin
    g.engage
  rescue AASM::InvalidTransition => e
    e.failures
  end
end
case_run("guard_err_attrs") do
  g = Guarded.new(nil)
  begin
    g.engage
  rescue AASM::InvalidTransition => e
    [e.event_name, e.originating_state]
  end
end
case_run("guard_array_blocked")       { TwoGuards.new.go }
case_run("guard_array_failures") do
  begin
    TwoGuards.new.go
  rescue AASM::InvalidTransition => e
    e.failures
  end
end
case_run("unless_allowed")            { Unlessed.new(false).go }
case_run("unless_blocked")            { Unlessed.new(true).go }
case_run("unless_blocked_failures") do
  begin
    Unlessed.new(true).go
  rescue AASM::InvalidTransition => e
    e.failures
  end
end
case_run("event_guard_allowed") do
  e = EventGuard.new(true)
  e.go
  e.aasm.current_state
end
case_run("event_guard_blocked")       { EventGuard.new(false).go }
case_run("event_guard_may") do
  [EventGuard.new(true).may_go?, EventGuard.new(false).may_go?]
end
case_run("if_guard_blocked")          { IfGuard.new.go }

# --- guard + event args --------------------------------------------------------

case_run("arg_guard_b") do
  a = ArgGuard.new
  a.go(15)
  a.aasm.current_state
end
case_run("arg_guard_c") do
  a = ArgGuard.new
  a.go(5)
  a.aasm.current_state
end
case_run("arg_guard_may")             { [ArgGuard.new.may_go?(15), ArgGuard.new.may_go?(5)] }

# --- to_state selection --------------------------------------------------------

case_run("multi_to_default") do
  m = MultiTo.new
  m.go
  m.aasm.current_state
end
case_run("multi_to_pick_c") do
  m = MultiTo.new
  m.go(:c)
  m.aasm.current_state
end
case_run("multi_to_pick_b") do
  m = MultiTo.new
  m.go(:b)
  m.aasm.current_state
end
case_run("multi_to_invalid_arg") do
  m = MultiTo.new
  m.go(:zzz)
  m.aasm.current_state
end

# --- transitions from any state (no :from) --------------------------------------

case_run("any_from_b") do
  r = Resettable.new
  r.to_b
  r.reset
  r.aasm.current_state
end
case_run("any_may") do
  r = Resettable.new
  r.to_b
  r.may_reset?
end

# --- whiny_transitions ----------------------------------------------------------

case_run("whiny_false_silent")        { Silent.new.go }
case_run("whiny_false_bang")          { Silent.new.go! }
case_run("whiny_false_state_unchanged") do
  s = Silent.new
  s.go
  s.aasm.current_state
end
case_run("whiny_false_may")           { Silent.new.may_go? }
case_run("whiny_false_current_event") do
  s = Silent.new
  s.go
  s.aasm.current_event
end

# --- InstanceBase API ------------------------------------------------------------

case_run("inst_states_permitted")     { Guarded.new(true).aasm.states(permitted: true).map(&:name) }
case_run("inst_states_not_permitted") { Guarded.new(false).aasm.states(permitted: false).map(&:name) }
case_run("inst_events_permitted")     { Guarded.new(true).aasm.events(permitted: true).map(&:name) }
case_run("inst_events_not_permitted") { Guarded.new(false).aasm.events(permitted: false).map(&:name) }
case_run("inst_events_reject")        { Job.new.aasm.events(reject: [:run, :finish]).map(&:name) }
case_run("inst_events_from_state")    { Job.new.aasm.events(state: :done).map(&:name) }
case_run("inst_permitted_transitions") do
  Guarded.new(true).aasm.permitted_transitions.map { |t| {event: t[:event], state: t[:state]} }
end
case_run("inst_fire") do
  j = Job.new
  j.aasm.fire(:run)
  j.aasm.current_state
end
case_run("inst_fire_bang")            { Job.new.aasm.fire!(:run) }
case_run("inst_fire_string") do
  j = Job.new
  j.aasm.fire("run")
  j.aasm.current_state
end
case_run("inst_fire_with_to_state") do
  m = MultiTo.new
  m.aasm.fire(:go, :c)
  m.aasm.current_state
end
case_run("inst_fire_unknown")         { Job.new.aasm.fire(:nope) }
case_run("inst_fire_unknown_msg") do
  begin
    Job.new.aasm.fire(:nope)
  rescue AASM::UndefinedEvent => e
    e.message
  end
end
case_run("inst_fire_bang_unknown_msg") do
  begin
    Job.new.aasm.fire!(:nope)
  rescue AASM::UndefinedEvent => e
    e.message
  end
end
case_run("inst_may_fire_event")       { [Job.new.aasm.may_fire_event?(:run), Job.new.aasm.may_fire_event?(:finish)] }
case_run("inst_fire_unknown_event_method") { MultiTo.new.aasm.fire(:nonexistent) }

# --- multiple state machines ------------------------------------------------------

case_run("multi_left_initial")        { DoubleMachine.new.aasm(:left).current_state }
case_run("multi_right_initial")       { DoubleMachine.new.aasm(:right).current_state }
case_run("multi_left_fire") do
  d = DoubleMachine.new
  d.aasm(:left).fire(:increment)
  d.aasm(:left).current_state
end
case_run("multi_promote_direct") do
  d = DoubleMachine.new
  d.promote
  d.aasm(:right).current_state
end
case_run("multi_left_attribute")      { DoubleMachine.aasm(:left).attribute_name }
case_run("multi_right_attribute")     { DoubleMachine.aasm(:right).attribute_name }
case_run("multi_class_states")        { DoubleMachine.aasm(:left).states.map(&:name) }
case_run("multi_class_events")        { DoubleMachine.aasm(:right).events.map(&:name) }
case_run("multi_unknown_machine")     { DoubleMachine.new.aasm(:middle) }
case_run("multi_unknown_machine_msg") do
  begin
    DoubleMachine.new.aasm(:middle)
  rescue AASM::UnknownStateMachineError => e
    e.message
  end
end
case_run("multi_left_events_permitted") { DoubleMachine.new.aasm(:left).events(permitted: true).map(&:name) }
case_run("multi_machines_isolated") do
  d = DoubleMachine.new
  d.aasm(:left).fire(:increment)
  [d.aasm(:left).current_state, d.aasm(:right).current_state]
end

# --- column / attribute_name -------------------------------------------------------

case_run("column_default_machine")    { Columned.aasm.attribute_name }
case_run("column_named_machine")      { LateColumn.aasm(:late).attribute_name }
case_run("column_run") do
  c = Columned.new
  c.go
  c.aasm.current_state
end

# --- inheritance -------------------------------------------------------------------

case_run("inherit_initial")           { Childish.new.aasm.current_state }
case_run("inherit_fire") do
  c = Childish.new
  c.advance
  c.aasm.current_state
end
case_run("inherit_extra") do
  c = Childish.new
  c.advance
  c.extra_event
  c.aasm.current_state
end
case_run("inherit_parent_states")     { Parent.aasm.states.map(&:name) }
case_run("inherit_child_states")      { Childish.aasm.states.map(&:name) }
case_run("inherit_parent_extra_raises") { Parent.new.extra_event }
case_run("inherit_grandchild") do
  g = GrandChild.new
  g.advance
  g.extra_event
  g.aasm.current_state
end
case_run("inherit_grandchild_states") { GrandChild.aasm.states.map(&:name) }

# --- initial_state ------------------------------------------------------------------

case_run("initial_proc_first")        { ProcInitial.new(:first).aasm.current_state }
case_run("initial_proc_second")       { ProcInitial.new(:second).aasm.current_state }
case_run("initial_proc_switch") do
  p = ProcInitial.new(:first)
  p.switch
  p.aasm.current_state
end
case_run("initial_dsl_state")         { InitialDsl.new.aasm.current_state }

# --- aasm_event_fired / aasm_event_failed hooks ---------------------------------------

case_run("hook_fired") do
  h = Hooked.new
  h.go
  h.events_log
end
case_run("hook_fired_then_failed") do
  h = Hooked.new
  h.go
  h.go
  h.events_log
end

# --- error callbacks --------------------------------------------------------------------

case_run("error_swallow") do
  e = ErrorSwa.new
  [e.boom, e.log]
end
case_run("error_swallow_state")       { ErrorSwa.new.aasm.current_state }
case_run("error_falsy_still_swallows") { ErrorFalsy.new.boom }
case_run("error_reraise")             { ErrorReraise.new.boom }
case_run("error_reraise_msg") do
  begin
    ErrorReraise.new.boom
  rescue RuntimeError => e
    e.message
  end
end
case_run("error_global") do
  e = ErrorGlobal.new
  [e.boom, e.log]
end

# --- callbacks via event/transition options ----------------------------------------------

case_run("opt_bang_log") do
  o = OptCallbacks.new
  o.go!
  o.log
end
case_run("opt_silent_log") do
  o = OptCallbacks.new
  o.go
  o.log
end

# --- namespace ------------------------------------------------------------------------------

case_run("ns_state_pred")             { Namespaced.new.st_pending? }
case_run("ns_event_method") do
  n = Namespaced.new
  n.ship_st
  n.st_shipped?
end
case_run("ns_event_bang") do
  n = Namespaced.new
  n.ship_st!
  n.st_shipped?
end
case_run("ns_may")                    { Namespaced.new.may_ship_st? }
case_run("ns_const")                  { Namespaced::STATE_ST_PENDING }
case_run("ns_class_states")           { Namespaced.aasm(:status).states.map(&:name) }
case_run("ns_human_state")            { Namespaced.new.aasm(:status).human_state }
case_run("ns_states_for_select")      { Namespaced.aasm(:status).states_for_select }
case_run("ns_events_permitted")       { Namespaced.new.aasm(:status).events(permitted: true).map(&:name) }
case_run("true_ns_state")             { TrueNs.new.vehicle_parked? }
case_run("true_ns_event") do
  t = TrueNs.new
  t.drive_vehicle
  t.vehicle_driving?
end
case_run("true_ns_const")             { TrueNs::STATE_VEHICLE_PARKED }

# --- method overriding (warns, still replaces) ----------------------------------------------

case_run("override_replaced")         { Overridden.new.sleeping? }
case_run("override_run") do
  o = Overridden.new
  o.run
  o.sleeping?
end

# --- event without transitions ----------------------------------------------------------------

case_run("empty_event_may")           { Empty.new.may_noop? }
case_run("empty_event_raises")        { Empty.new.noop }
case_run("empty_event_msg") do
  begin
    Empty.new.noop
  rescue AASM::InvalidTransition => e
    e.message
  end
end

# --- legacy :on_transition -------------------------------------------------------------------

case_run("on_transition_legacy") do
  l = Legacy.new
  l.go
  l.ot_called
end

# --- binding_event ------------------------------------------------------------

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

case_run("binding_bang_state") do
  b = Bound.new
  b.first!
  b.aasm.current_state
end
case_run("binding_silent_state") do
  b = Bound.new
  b.first
  b.aasm.current_state
end
case_run("binding_may_first") { Bound.new.may_first? }
case_run("binding_second_after_first") do
  b = Bound.new
  b.first!
  b.may_second?
end

# --- no_direct_assignment --------------------------------------------------------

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

case_run("noassign_raises") { NoAssign.new.aasm_state = :b }
case_run("noassign_msg") do
  begin
    NoAssign.new.aasm_state = :b
  rescue AASM::NoDirectAssignmentError => e
    e.message
  end
end
case_run("noassign_event_still_works") do
  n = NoAssign.new
  n.go
  n.aasm.current_state
end

# --- timestamps --------------------------------------------------------------------

class Ts
  include AASM
  attr_accessor :sleeping_at, :running_at
  aasm timestamps: true do
    state :sleeping, initial: true
    state :running
    event :run do
      transitions from: :sleeping, to: :running
    end
  end
end

case_run("ts_running_set") do
  t = Ts.new
  t.run
  t.running_at.class.to_s
end
case_run("ts_sleeping_nil") do
  t = Ts.new
  t.run
  t.sleeping_at
end
case_run("ts_bang_sets") do
  t = Ts.new
  t.run!
  t.running_at.nil?
end
