module AASM
  # Values that flow through event arguments, guards and callbacks.
  alias Arg = Symbol | String | Int32 | Int64 | Float64 | Bool | Nil
  alias CbArg = Arg | Exception

  # What a callback may return; truthiness is normalized at invocation
  # (Ruby callbacks return any value, only nil/false are falsy).
  alias CbResult = Bool | Nil | Int32 | Int64 | Float64 | String | Symbol |
                   Array(String) | Array(CbArg)

  # Callback proc: receives the record and the full argument array (in
  # Ruby the record is `self` via instance_exec and args are positional
  # — documented deviation).
  alias CbProc = Proc(Entity, Array(CbArg), CbResult)

  # Callback subjects: method names (Symbol/String), procs, callback
  # objects or arrays thereof.
  alias Cb = Symbol | String | CbProc | CallbackObject | Array(Cb)

  # Class-based callbacks (the gem instantiates the class per
  # invocation with (record, *args); the port receives an instance and
  # calls it per invocation — documented deviation).
  module CallbackObject
    abstract def call(record : Entity, args : Array(CbArg)) : CbResult
  end

  # runtime normalization of DSL callback values (symbols, procs,
  # nested arrays)
  def self.to_cb(v) : Cb
    case v
    when Symbol, String, CallbackObject then v
    when Array
      v.map { |x| to_cb(x).as(Cb) }
    else
      raise ArgumentError.new("cannot use #{v.inspect} as an AASM callback")
    end
  end

  # Proc values are wrapped (Proc types are invariant in Crystal, so a
  # proc returning e.g. Array(String) is not a CbProc directly); the
  # wrapper normalizes the result to Ruby truthiness.
  def self.to_cb(proc : Proc(Entity, Array(CbArg), R)) : CbProc forall R
    ->(rec : Entity, args : Array(CbArg)) : CbResult {
      res = proc.call(rec, args)
      res.nil? ? nil : (res == false ? false : true)
    }
  end

  def self.to_cbs(v) : Array(Cb)
    case v
    when Array then v.map { |x| to_cb(x).as(Cb) }
    else            [to_cb(v).as(Cb)]
    end
  end

  # Tuple -> Array(CbArg) for the generated event methods.
  def self.build_args(args) : Array(CbArg)
    a = [] of CbArg
    args.each { |x| a << x.as(CbArg) }
    a
  end
end
