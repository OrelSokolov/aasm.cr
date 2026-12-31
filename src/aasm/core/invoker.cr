module AASM
  module Core
    # Callback invocation (the gem's Invoker + literal/proc/class
    # invokers collapsed into one dispatcher).
    #
    # Truthiness mirrors the gem:
    # - a single callback returns its own result (falsy result is logged
    #   into the failures buffer);
    # - an Array subject under `guard` returns `all?`, under `unless`
    #   returns `all? { !... }`;
    # - an Array subject WITHOUT guard/unless options returns the mapped
    #   results array in Ruby — always truthy — so here it always
    #   returns true after invoking every item. This is what makes a
    #   DSL-block `error` callback swallow exceptions even when the
    #   callback itself returns false (the gem wraps DSL callbacks in
    #   arrays);
    # - a nil subject returns the default value (false for event
    #   callbacks — the error-callback `|| raise` chain relies on it).
    module Invoker
      def self.invoke(subject : Cb?, record : Entity, args : Array(CbArg),
                      options : Hash(String, Bool) = {} of String => Bool,
                      failures : Array(String) = [] of String,
                      default : Bool = false) : Bool
        case subject
        when Array(Cb)
          if options["guard"]?
            subject.all? { |cb| invoke(cb, record, args, options, failures) }
          elsif options["unless"]?
            subject.all? { |cb| !invoke(cb, record, args, options, failures) }
          else
            subject.each { |cb| invoke(cb, record, args, options, failures) }
            true
          end
        when Symbol
          result = record.__aasm_dispatch(subject, args)
          failures << ":#{subject}" unless result
          result
        when String
          result = record.__aasm_dispatch(subject, args)
          failures << subject.inspect unless result
          result
        when CbProc
          result = subject.call(record, args)
          truthy = !result.nil? && result != false
          failures << "proc" unless truthy
          truthy
        when CallbackObject
          result = subject.call(record, args)
          truthy = !result.nil? && result != false
          failures << "callback" unless truthy
          truthy
        else
          default
        end
      end

      def self.guard_invoke(subject : Cb?, record : Entity, args : Array(CbArg),
                            failures : Array(String)) : Bool
        invoke(subject, record, args, {"guard" => true}, failures)
      end

      def self.unless_invoke(subject : Cb?, record : Entity, args : Array(CbArg),
                             failures : Array(String)) : Bool
        invoke(subject, record, args, {"unless" => true}, failures)
      end
    end
  end
end
