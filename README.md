# aasm.cr [![CI](https://github.com/OrelSokolov/aasm.cr/actions/workflows/ci.yml/badge.svg)](https://github.com/OrelSokolov/aasm.cr/actions/workflows/ci.yml) [![Release](https://github.com/OrelSokolov/aasm.cr/actions/workflows/release.yml/badge.svg)](https://github.com/OrelSokolov/aasm.cr/actions/workflows/release.yml)

A 1:1 Crystal port of [aasm/aasm](https://github.com/aasm/aasm)
**6.0.0** — state machines for plain Ruby objects, now for plain
Crystal objects. Suite: 151 examples, 0 failures; the oracle replays
behavior recorded from the real gem (states, events, transitions,
guards, the full callback chain, multiple machines, inheritance,
namespaces, whiny modes), byte-for-byte.

## Installation

```yaml
dependencies:
  aasm_cr:
    github: OrelSokolov/aasm.cr
```

```sh
shards install
```

No dependencies.

## Usage

```crystal
require "aasm_cr"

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
    event :fail do
      transitions from: [:sleeping, :running], to: :failed
    end
  end
end

job = Job.new
job.sleeping?          # => true
job.may_run?           # => true
job.run!               # => true
job.aasm.current_state # => :running
job.run!               # raises AASM::InvalidTransition (whiny by default)
```

Guards, the callback chain and everything else mirror the gem:

```crystal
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

    event :step, ensure: ->(rec : AASM::Entity, args : Array(AASM::CbArg)) {
      rec.as(GrandOrder).rec "een"
    } do
      before { |rec, args| rec.as(GrandOrder).rec "eb" }
      before_success { |rec, args| rec.as(GrandOrder).rec "ebs" }
      success { |rec, args| rec.as(GrandOrder).rec "es" }
      after { |rec, args| rec.as(GrandOrder).rec "ea" }
      transitions from: :alpha, to: :beta do
        after { |rec, args| rec.as(GrandOrder).rec "ta" }
        success { |rec, args| rec.as(GrandOrder).rec "ts" }
      end
    end

    before_all_events { |rec, args| rec.as(GrandOrder).rec "bae" }
    after_all_events { |rec, args| rec.as(GrandOrder).rec "aae" }
    after_all_transitions { |rec, args| rec.as(GrandOrder).rec "aat" }
    ensure_on_all_events { |rec, args| rec.as(GrandOrder).rec "enoae" }
  end

  def sbe_a; rec "sbe_a"; end
  # ...
end

GrandOrder.new.step!
# => ["bae", "eb", "sbe_a", "se_a", "aat", "ta", "sbe_b", "sen_b",
#     "ebs", "ts", "es", "sae_a", "sae_b", "ea", "aae", "een", "enoae"]
# — the exact order the gem produces (oracle case order_bang_log)
```

## Feature comparison vs aasm 6.0.0

| Feature | Original (aasm) | Port (aasm.cr) | Status |
|---|---|---|---|
| `include AASM` + `aasm do ... end` DSL | ✅ | Same (compile-time macro) | ✅ |
| States, `initial: true` / first-state / `initial_state` (Symbol or Proc) | ✅ | Same | ✅ |
| Events: `event :x do ... end`, `transitions from:, to:` (`from:` arrays, no-`from` = any state, `to:` arrays) | ✅ | Same | ✅ |
| Generated methods: `state?`, `may_event?`, `event`, `event!`, `event_without_validation!`, `STATE_X` constants | ✅ | Same | ✅ |
| Guards: transition/event-level, `guard:`/`guards:`/`if:`/`unless:`, Symbol/proc/array, failures in `InvalidTransition` | ✅ | Same | ✅ |
| Guards with event arguments (`run(15)`, `may_run?(:running)`) | ✅ | Same (typed `AASM::CbArg` union) | ✅ |
| to-state selection: `go(:c)` among `to: [:b, :c]`, invalid to-state reclassified into args | ✅ | Same | ✅ |
| Callbacks: `before`/`before_success`/`success`/`after`/`error`/`ensure` (event), `after_all_transitions` (transition), `*_all_events`, `error_on_all_events`, `ensure_on_all_events` | ✅ | Same (⚠️ `ensure` via event options — it is a Crystal keyword) | ✅ |
| State callbacks: `before_exit`/`exit`/`after_exit`/`before_enter`/`enter`/`after_enter` | ✅ | Same | ✅ |
| Callback ordering (bang vs silent: success-group only for persisted events) | ✅ | Same, oracle `order_bang_log`/`order_silent_log` | ✅ |
| Error callbacks: DSL-block swallow semantics (array truthiness), global fallback, re-raise | ✅ | Same, oracle `error_*` cases | ✅ |
| `whiny_transitions` (default true in 6.0) — raise vs silent false | ✅ | Same | ✅ |
| `event :x, binding_event: :y` — fires the bound event after the transition (bang when the parent was bang) | ✅ | Same | ✅ |
| `no_direct_assignment: true` — guarded column writer (`NoDirectAssignmentError`) | ✅ | Same (writer generated only when the option is on) | ✅ |
| `timestamps: true` — sets `"#{state}_at"` on transitions | ✅ | Same (the `state_at` properties are macro-generated; Ruby requires the user's attr_accessor and skips silently when absent) | ✅ |
| `aasm with_klass: MyBase` — custom DSL class | ✅ | Compile-time error (the DSL methods are fixed class methods) | ❌ not supported |
| `aasm.current_state`, `current_event`, `from_state`/`to_state`, `human_state`, `display:` | ✅ | Same | ✅ |
| `aasm.states/events(permitted:, state:, reject:)`, `permitted_transitions`, `aasm.fire/fire!` (Symbol **and** String names) | ✅ | Same | ✅ |
| Class level: `Job.aasm.states_for_select`, `initial_state`, `attribute_name`, `from_states_for_state`, `human_event_name` | `Job.aasm(...)` | `Job.aasm_base(...)` (name taken by the declaration macro) | ⚠️ renamed |
| Multiple state machines per class (`aasm(:left) do ... end`) | ✅ | Same | ✅ |
| Inheritance: subclass clones machines, extension never leaks to parent | ✅ | Same | ✅ |
| `column:` option / `attribute_name` defaults (`:aasm_state`, machine name) | ✅ | Same (plain persistence: column is advisory) | ✅ |
| `namespace:` (Symbol and `true`) — mangled methods and constants | ✅ | Same | ✅ |
| Method override on generated predicates (gem warns, still replaces) | ✅ | Same (no warning — no logger) | ⚠️ no warning |
| Errors: `AASM::InvalidTransition` (message + failures), `UndefinedState`, `UndefinedEvent`, `UnknownStateMachineError`, `NoDirectAssignmentError` | ✅ | Same classes & messages | ✅ |
| ActiveRecord/Mongoid/Dynamoid/Sequel/Redis persistence layers | ✅ | Not ported (ORM-specific) | ❌ out of scope |
| I18n display names / `human_event_name` | ✅ (needs I18n) | Raises `NameError`, like the gem without I18n loaded | ⚠️ no I18n |
| minitest/rspec matchers, Rails generators | ✅ | Not ported | ❌ out of scope |

## Deviations (static typing, documented in PLAN.md)

- **Callback dispatch**: Ruby invokes Symbol/String callbacks via
  `send`. Crystal has no runtime `send`, so `macro finished` generates
  a dispatch case over the methods of every AASM class. Dispatchable
  methods must take no arguments, or only arguments restricted to
  `AASM::CbArg` members (no defaults, no splats) — anything else
  raises `NoMethodError` when used as a callback.
- **Callback procs** receive `(record, args)` with the record typed as
  `AASM::Entity` (Ruby: `instance_exec` with the record as `self`);
  cast inside with `.as(MyClass)`. Proc return types are normalized to
  Ruby truthiness.
- **Class-callback objects**: pass an instance including
  `AASM::CallbackObject` (`call(record, args)`); the gem passes the
  class and instantiates it per invocation.
- `Klass.aasm(name)` → `Klass.aasm_base(name)`; instance `obj.aasm`
  keeps the name. Calling `Klass.aasm(...)` raises a compile-time error
  pointing to `aasm_base`.
- `with_klass` raises a compile-time error (see the table); the
  remaining aasm options (create_scopes, whiny_persistence,
  use_transactions, ...) are accepted into the config for
  compatibility but have no effect with plain persistence, exactly the
  fields the gem itself only uses in its ORM layers.
- `raise "str"` in Crystal raises `Exception`, not `RuntimeError` —
  raise `RuntimeError.new(...)` explicitly when the distinction
  matters.
- No `throw/catch(:halt_aasm_chain)` (state-callback chain halting),
  no `dup` state reset (`initialize_dup`), no String to-state
  arguments (`fire("run")` works, `run("running")` does not).

## Oracle

`oracle/cases.rb` runs 151 cases against the vendored real gem
(`oracle/src`, aasm 6.0.0 + concurrent-ruby):

```sh
ruby oracle/cases.rb > oracle/expected.yml
```

`spec/oracle_spec.cr` replays every case 1:1 against the Crystal port
and must reproduce `oracle/expected.yml` exactly.

## Development

```sh
crystal spec    # 151 examples
```
