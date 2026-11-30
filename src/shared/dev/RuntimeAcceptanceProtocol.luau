-- Versioned diagnostic contract, not gameplay authority. No secrets here.
local Protocol = {}
Protocol.Schema = 1
Protocol.Store = "Game1RuntimeAcceptanceV1"
Protocol.MaxCaptureSeconds = 120
Protocol.MaxClientBytes = 200000
Protocol.MaxCaseBytes = 300000
Protocol.Cases = {
    {id="idle", title="01 · Покой", instruction="Встань на главной площади. Не двигайся и не вращай камеру 30 секунд.", expected="Картинка стабильна: нет заметных зависаний или дрожания.", minimum=25, target=30},
    {id="route", title="02 · Мир / LOD", instruction="45 секунд беги по одному маршруту между зданиями и обратно. Вращай камеру.", expected="Близкие здания и заборы не исчезают; нет заметных рывков при подгрузке.", minimum=35, target=45},
    {id="sword", title="03 · Меч", instruction="Возьми меч. Атакуй стоя и на ходу, начни и останови бег во время удара. Повтори боком, назад и у стены.", expected="Ноги и корпус движутся плавно; при ударе о стену есть отскок.", minimum=20, target=20},
    {id="bow", title="04 · Лук", instruction="Сделай 5 выстрелов стоя и 5 на ходу. Меняй движение во время выстрела, целься вверх и вниз.", expected="Нет рывков корпуса и ног; стрельба и прицеливание работают в движении.", minimum=30, target=30},
    {id="mnpc", title="05 · Монстры / NPC", instruction="Сражайся с Gremlin и Guard, бегай во время их атак, используй препятствия. Убей Guard и посмотри на тело. Warsmith — если рядом.", expected="Преследование и атаки работают; труп не возвращается в исходную позу.", minimum=30, target=30},
    {id="observer", title="06 · Два клиента", instruction="Зайди вторым аккаунтом на тот же сервер. По очереди атакуйте, двигайтесь, меняйте направление, проверьте смерть и LOD.", expected="Оба клиента видят корректные атаки, повороты и смерть. Если второго клиента нет — пропусти.", minimum=30, target=30},
    {id="density", title="07 · Много существ", instruction="45 секунд находись в самой плотной существующей зоне MNPC. Спровоцируй ближайших врагов, если возможно.", expected="Нет заметных зависаний; существа продолжают двигаться и атаковать.", minimum=35, target=45},
    {id="recovery", title="08 · Восстановление", instruction="Вернись в ту же точку и направление камеры, что в тесте 01. Не двигайся 30 секунд.", expected="Картинка снова стабильна, рядом нет исчезнувших или зависших объектов.", minimum=25, target=30},
}
-- Pure deadline policy shared by the UI and offline tests. PASS is a manual
-- observation, not an automatic performance or animation acceptance gate.
function Protocol.ClockState(case, elapsed)
    local remaining=math.max(0,math.ceil(case.target-elapsed))
    return remaining, elapsed>=case.target, elapsed>=Protocol.MaxCaptureSeconds
end
function Protocol.ValidVerdict(value)
    return value == "PASS" or value == "FAIL" or value == "SKIP" or value == "INCOMPLETE"
end
return table.freeze(Protocol)
