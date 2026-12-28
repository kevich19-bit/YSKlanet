# Знаки YSKlanet

<img src="../Resources/MatrixFold.png" width="136" alt="Лента"> <img src="../Resources/MatrixLayers.png" width="136" alt="Слои"> <img src="../Resources/MatrixKnot.png" width="136" alt="Узел"> <img src="../Resources/PlanetStill.png" width="136" alt="Сфера">

Нажмите **YSKlanet → Шрифт и знак**. «Лента» выбрана по умолчанию в версии 7. «Слои» напоминают разложенные материалы. «Узел» плотнее и хорошо читается в крупном размере. «Сфера» возвращает предыдущую сцену. Вариант «Без знака» освобождает место для названия проекта. Изменения можно отменить до применения. Выбор знака в панели не меняет имя приложения, системный значок в Finder или идентификатор пакета.

Три [точечные поверхности](../Sources/MatrixScene.swift) вычисляются в Metal с проверкой глубины. У [сферы](../Sources/PlanetMetal.swift) собственные орбиты, медные кольца и спутники. [Окно](../Sources/Orbit.swift) передаёт локальное положение курсора [модели движения](../Sources/PlanetFlight.swift). После затухания обновление останавливается. Текст, кнопки и списки не следуют за указателем. При экономии ресурсов, уменьшении движения или недоступности Metal остаётся статичный кадр. Управление курсором можно отключить в самой панели.

## Воспроизведение

Для обычной сборки графика уже есть в Resources. Чтобы проверить ракурсы на Mac с Metal, выполните из корня проекта следующие команды.

```sh
mkdir -p .build/modules
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 \
  -warnings-as-errors -O -target "$(uname -m)-apple-macosx14.0" \
  Sources/MatrixScene.swift Tools/RenderMatrix.swift -o .build/RenderMatrix
.build/RenderMatrix .build/MatrixProofs --proofs
```

Проверьте 75 ракурсов и шесть нейтральных изображений. Мелкие варианты имеют отдельную плотность точек. Копируйте в Resources только просмотренные нейтральные изображения. Для [оригинальной иконки](../Resources/Planet.icns) с десятью размерами от 16 до 1024 пикселей используйте `./Tools/planet-art.sh`. Эта команда заменит её ресурсы. После изменения ресурсов пересоберите пару программ.

[Настройка краёв](Effects.ru.md) · [Шрифты](Typography.md)
