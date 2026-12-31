module AASM
  module Core
    class State
      getter name : Symbol
      getter state_machine : StateMachine
      getter default_display_name : String
      getter callbacks : Hash(Symbol, Cb)

      def initialize(@name : Symbol, @state_machine : StateMachine,
                     display : String?, @callbacks : Hash(Symbol, Cb))
        @default_display_name = display || @name.to_s.gsub('_', " ").capitalize
      end

      def ==(other : Symbol) : Bool
        @name == other
      end

      def to_s : String
        @name.to_s
      end

      # Fires :before_enter/:enter/:after_enter/:before_exit/:exit/
      # :after_exit callbacks stored in the state options. The gem wraps
      # these in catch(:halt_aasm_chain); Crystal has no throw/catch, so
      # halting the chain from a callback is not supported (documented
      # deviation).
      def fire_callbacks(action : Symbol, record : Entity, args : Array(CbArg)) : Nil
        if (cb = @callbacks[action]?)
          Invoker.invoke(cb, record, args)
        end
      end

      def display_name : String
        # no I18n layer in the port: always the default display name
        @default_display_name
      end

      def for_select : Tuple(String, String)
        {display_name, @name.to_s}
      end
    end
  end
end
