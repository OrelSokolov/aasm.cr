# Regression (spec/block_dispatch_spec.cr): методы, ТРЕБУЮЩИЕ блок,
# исключаются из case-диспетчера колбэков (`macro finished` в
# src/aasm_cr.cr, aasm_block_required?). До фильтра AASM-класс с таким
# методом в ПРЕДКАХ не компилировался вовсе: скан генерировал
# `self.with_lock()` без блока — «'X#with_lock' is expected to be
# invoked with a block». Реальный кейс: active_record_cr
# (ApplicationRecord → Base) с `with_lock(&block)` у модели,
# включающей AASM.
#
# Оба стиля определения: var-стиль (тело зовёт block.call — block_arg
# виден скану) и yield-стиль (тело `yield` — block_arg скан теряет,
# ловится текстом тела). Первая проверка — сам факт компиляции +
# живой диспатч символ-колбэка рядом с блоковыми методами предков;
# вторая — отфильтрованное имя уходит в NoMethodError.
require "spec"
require "../src/aasm_cr"

module YieldLockHost
  def yield_lock(&block) : Nil
    yield
  end

  def unlocked? : Bool
    true
  end
end

class VarLockParent
  def var_lock(&block) : Nil
    block.call
  end
end

class BlockDispatchJob < VarLockParent
  include YieldLockHost
  include AASM

  aasm do
    state :idle, initial: true
    state :busy

    event :start do
      transitions from: :idle, to: :busy, guard: :unlocked?
    end
  end
end

describe "dispatch codegen skips block-requiring methods" do
  it "compiles an AASM class with block-arg ancestor methods and dispatches guards" do
    job = BlockDispatchJob.new
    # guard :unlocked? идёт через __aasm_dispatch case — компилируется
    # рядом с недиспатчируемыми yield_lock/var_lock из предков.
    job.may_start?.should be_true
    job.start!.should be_true
    job.busy?.should be_true
    job.idle?.should be_false
  end

  it "raises NoMethodError when a block-requiring method name is dispatched" do
    job = BlockDispatchJob.new
    expect_raises(NoMethodError) { job.__aasm_dispatch(:yield_lock, [] of AASM::CbArg) }
    expect_raises(NoMethodError) { job.__aasm_dispatch(:var_lock, [] of AASM::CbArg) }
  end
end
