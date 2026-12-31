# aasm_cr — 1:1 порт aasm 6.0.0 (ядро DSL + plain persistence) на Crystal

Оригинал: [aasm/aasm](https://github.com/aasm/aasm) 6.0.0 (июль 2026),
вендорен в `oracle/src` (+ concurrent-ruby 1.3.8 — единственная
runtime-зависимость гема, нужна только оракулу; порт зависимостей не
имеет).

## Статус

**Готово, зелёное**: 151 пример (`crystal spec`):
- `spec/oracle_spec.cr` — 141 кейс, снятый с настоящего гема
  (`ruby oracle/cases.rb > oracle/expected.yml`), воспроизводится
  побайтно: состояния/события/переходы, guard'ы (symbol/proc/array,
  event-level, unless, if, с аргументами), выбор to-state
  (`go(:c)`, невалидный to-state переклассифицируется в аргумент),
  ПОЛНЫЙ порядок колбэков (кейс `order_bang_log`/`order_silent_log`:
  17 колбэков в точной последовательности гема, включая то, что
  success-группа срабатывает только у bang-событий), error-колбэки
  (семантика «проглатывания» через truthiness массива — даже falsy
  DSL-block error-колбэк гасит исключение, как в геме), ensure,
  whiny_transitions (default true в 6.0.0), несколько машин на класс,
  наследование (клонирование машин, изоляция родителя, внук),
  initial_state Proc/Symbol, namespace: :sym и namespace: true,
  column/attribute_name, states(permitted:)/events(permitted:,
  reject:, state:), permitted_transitions, fire/fire! с Symbol И
  String, ошибки (InvalidTransition с failures в сообщении,
  UndefinedEvent, UndefinedState, UnknownStateMachineError,
  NoMethodError), on_transition (legacy), override сгенерированных
  предикатов, binding_event (связанное событие срабатывает сразу после
  перехода, bang-форма при bang-родителе), no_direct_assignment
  (генерация защищённого writer'а колонки, NoDirectAssignmentError),
  timestamps (глобальный after_all_transitions-колбэк выставляет
  `#{state}_at`; свойства `state_at` генерируются макросом — в Ruby их
  объявляет пользователь через attr_accessor, при отсутствии гем молча
  пропускает).

## Архитектура

- `include AASM` (`macro included`): включает `AASM::Entity`
  (инстансный слой: `aasm(name)`, plain persistence, оркестрация
  `__aasm_fire_event` с точным порядком колбэков гема), расширяет
  `AASM::ClassMethods` (DSL-методы), регистрирует класс в
  `AASM::StateMachineStore` (ключ — имя класса, переход по parent-
  цепочке заменяет ancestor-fallback гема), ставит `macro inherited`
  (клонирование машин в подкласс — как `initialize_copy` гема).
- `aasm do ... end` — МАКРОС: обходит AST блока, генерирует
  `state?`/`may_event?`/`event`/`event!`/`event_without_validation!` +
  константы `STATE_*` (с учётом namespace-манглинга), затем
  вставляет тело блока в class body — DSL-вызовы (`state`, `event`,
  `transitions`, ...) разрешаются в class-методы и исполняются на
  старте программы, наполняя runtime-стор. Перегрузка
  `def self.aasm_base(name)` — рантайм-аксессор уровня класса.
- Диспатч колбэков-символов: `macro finished` генерирует
  `__aasm_dispatch` — case по диспатчируемым методам каждого
  AASM-класса (собственные + унаследованные, минус Object/Reference),
  паттерн cancancan.cr/action_pack.cr. Аналогично генерируется
  `__aasm_event_call` — (машина, имя события) → вызов оркестрации,
  для `aasm.fire(:x)` / `aasm.fire("x")` (в Crystal нет
  String#to_sym).
- Invoker (`src/aasm/core/invoker.cr`): семантика truthiness как в
  геме — одиночный колбэк возвращает свой результат (falsy →
  попадает в failures), массив под guard → `all?`, под unless →
  `all? { !... }`, массив без guard → всегда truthy (именно поэтому
  DSL-block error-колбэк «проглатывает» даже возвращая false — гем
  оборачивает DSL-колбэки в массивы), nil → default false (цепочка
  `|| raise` для error-колбэков).

## Отклонения (задокументированы; кейсы оракула 1:1 по семантике)

- `Klass.aasm(name)` → `Klass.aasm_base(name)`: имя `aasm` занято
  макросом декларации (def на классе перебивает макрос при
  наследовании/повторном открытии — проверено пробами). Инстансный
  `obj.aasm(name)` без изменений.
- Колбэки-символы: диспатчируемы методы с 0 аргументов или
  аргументами, ограниченными типами из `AASM::CbArg` (без дефолтов и
  splat'ов) — прочие дают NoMethodError при использовании. `send`
  в Crystal нет. Методы, ТРЕБУЮЩИЕ блок (например, AR `with_lock`),
  исключаются из диспатча фильтром `block_arg`/yield-сканом:
  `TypeNode#methods` отдаёт block-параметры НЕ ВСЕГДА — только у
  var-стиля (тело зовёт `block.call`) и рестрикций (`&b : Int32 ->`);
  yield-стиль (`def x(&b); yield; end`) и неиспользуемые `&b` теряют
  `block_arg` вовсе (Nop) — поэтому вторая проверка ищет `yield` в
  тексте тела. Over-filter безопасен (метод с «yield» в строке-литерале
  теряет только диспатч по имени — NoMethodError при попытке), miss
  ломает сборку целиком (`self.m()` без блока). Эмпирика и регрессия —
  spec/block_dispatch_spec.cr (обе формы: класс AR Base c var-стилем,
  модуль с yield-стилем; без фильтра файл не компилируется).
- Proc-колбэки получают `(record, args)` с record типа
  `AASM::Entity` (в Ruby record — это `self` через instance_exec);
  внутри каст `.as(MyClass)`. Proc-типы в Crystal инвариантны, поэтому
  proc-значения оборачиваются в нормализующий CbProc
  (`AASM.to_cb` forall-R). Возвращаемые значения нормализуются в
  Ruby-truthiness.
- Класс-колбэки: передаётся инстанс `AASM::CallbackObject`
  (`call(record, args)`), а не класс (гем инстанцирует класс на каждое
  срабатывание).
- Error-колбэки получают исключение первым элементом args:
  `error { |rec, args| args[0].as(Exception) }`.
- `ensure` — ключевое слово Crystal: DSL-block форма недоступна,
  только через опции события (`event :x, ensure: proc`) — в оракуле
  так же.
- `raise "str"` в Crystal даёт Exception, не RuntimeError (кейс
  error_reraise в спеке поднимает RuntimeError явно).
- Нет throw/catch(:halt_aasm_chain), нет `initialize_dup` (сброс
  состояния при dup), нет String to-state аргументов (`fire("run")`
  работает, `run("running")` нет).
- `aasm with_klass: X` — compile-time ошибка: DSL-методы в порту —
  фиксированные class-методы, подменить их классом нельзя. Прочие
  aasm-опции (create_scopes, whiny_persistence, use_transactions, ...)
  принимаются в конфиг для совместимости и инертны на
  plain-persistence — ровно те поля, которые и гем использует только в
  ORM-слоях.
- ORM-слои persistence (ActiveRecord/Mongoid/Dynamoid/Sequel/Redis),
  I18n-локализация, minitest/rspec-матчеры, Rails-генераторы — вне
  скопа. `human_event_name` поднимает NameError — ровно как гем без
  загруженного I18n. Конфиг-поля ORM-слоёв (whiny_persistence,
  use_transactions, ...) существуют для совместимости опций, на
  plain-persistence не влияют.

## Оракул

Гем 6.0.0 из rubygems (в `oracle/src`) + concurrent-ruby 1.3.8
(в `oracle/src/concurrent-ruby-1.3.8`), `$LOAD_PATH` в cases.rb:

```sh
ruby oracle/cases.rb > oracle/expected.yml   # ~141 строка, детерминировано
crystal spec                                  # реплей 1:1, 141 пример
```

Ruby: любой >= 3.0 (проверено на 4.0.9, homebrew); `err.log` —
stderr (deprecation-предупреждения о :on_transition — как в геме).
