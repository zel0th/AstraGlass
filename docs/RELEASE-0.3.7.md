# AstraGlass 0.3.7

В синастрии и транзитах карточки над колесом показывают, где искать каждую группу планет. Основная карта занимает внешнее кольцо. Внутреннее кольцо соответствует второй карте в синастрии и выбранной дате в транзитах. Подписи доступны на русском и английском. На самом колесе символы планет остались без дополнительных подписей.

В «Моих картах» и в списке «Из библиотеки…» теперь видно смещение UTC. Это помогает различить карты с одинаковым местным временем при переводе часов назад. Формат базы сохранён.

Для Москвы 26 октября 2014 года в 01:30 проверены оба вхождения. Первая запись с UTC+04:00 соответствует 21:30 UTC 25 октября, вторая с UTC+03:00 — 22:30 UTC того же дня. Проверка после открытия базы сопоставляет оба момента с расчётами Astrolog для каждого кольца в синастрии и транзитах.

## Установка

Для DMG и ZIP требуются Apple silicon и macOS 27 или новее. Откройте DMG или распакуйте ZIP, затем перенесите AstraGlass.app в «Программы». Встроены Astrolog 8.0 и офлайн-атлас. Авторские тексты в публичную сборку не входят. Подпись локальная (ad hoc), без Developer ID и нотариального заверения Apple. Контрольные суммы приведены в SHA256SUMS.

## English

The cards above the wheel now identify the outer and inner rings in synastry and transits. Saved chart lists show the UTC offset, so you can tell repeated local times apart. The regression test reopens both occurrences of 01:30 in Moscow on 26 October 2014 and checks each chart against the corresponding UTC instant in both modes.

Requires macOS 27 or later on Apple silicon. The DMG and ZIP contain the same ad hoc signed app with Astrolog 8.0 and the offline atlas. The app is not notarized by Apple. Interpretation texts are not included.
