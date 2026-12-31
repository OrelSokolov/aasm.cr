# Smoke example for the native-build CI job (ci.yml, `build`): builds
# into a real binary (full codegen + link) and runs it on Linux, macOS
# and Windows, exercising the DSL end to end — states, events, guards,
# queries, class-level access.
require "../src/aasm_cr"

class Job
  include AASM

  property attempts = 0

  aasm do
    state :sleeping, initial: true
    state :running
    state :done, display: "FINISHED"

    event :run do
      transitions from: :sleeping, to: :running
    end
    event :finish, if: :worked_hard? do
      transitions from: :running, to: :done
    end
  end

  def worked_hard?
    @attempts > 0
  end
end

job = Job.new
puts "initial: #{job.aasm.current_state}"          # sleeping
puts "sleeping?: #{job.sleeping?}"                 # true
puts "may_run?: #{job.may_run?}"                   # true
job.run!
puts "after run!: #{job.aasm.current_state}"       # running
puts "finish blocked: #{job.may_finish?}"          # false (guard)
job.attempts = 1
puts "finish allowed: #{job.may_finish?}"          # true
job.finish!
puts "after finish!: #{job.aasm.current_state}"    # done
puts "human_state: #{job.aasm.human_state}"        # FINISHED
puts "states: #{Job.aasm_base.states.map(&.name).inspect}"
puts "for_select: #{Job.aasm_base.states_for_select.inspect}"
