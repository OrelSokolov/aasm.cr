module AASM
  # Mirrors AASM::Configuration (aasm 6.0.0). AR/ORM-specific switches
  # exist for option compatibility; with plain persistence only
  # `column`, `whiny_transitions` and `namespace` change behavior.
  class Configuration
    # for all persistence layers: which database column to use?
    property column : Symbol?

    # let's cry if the transition is invalid
    property whiny_transitions : Bool?

    # for all persistence layers: create named scopes for each state
    property create_scopes : Bool?

    # for ActiveRecord: when the model is invalid, true -> raise, false -> return false
    property whiny_persistence : Bool?

    # for ActiveRecord: store the new state even if the model is invalid and return true
    property skip_validation_on_save : Bool?

    # for ActiveRecord: use transactions
    property use_transactions : Bool?

    # for ActiveRecord: use requires_new for nested transactions?
    property requires_new_transaction : Bool?

    # for ActiveRecord: use pessimistic locking
    property requires_lock : Bool | String | Nil

    # automatically set `"#{state_name}_at" = ::Time.now` on state changes
    property timestamps : Bool?

    # forbid direct assignment in aasm_state column (in ActiveRecord)
    property no_direct_assignment : Bool?

    property enum : Symbol?

    # namespace reader methods and constants
    property namespace : Symbol | Bool | Nil

    def initialize
      @column = nil
      @whiny_transitions = nil
      @create_scopes = nil
      @whiny_persistence = nil
      @skip_validation_on_save = nil
      @use_transactions = nil
      @requires_new_transaction = nil
      @requires_lock = nil
      @timestamps = nil
      @no_direct_assignment = nil
      @enum = nil
      @namespace = nil
    end
  end
end
