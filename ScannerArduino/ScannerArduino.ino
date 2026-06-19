#include <Wire.h>
#include <VL53L1X.h>
#include <Servo.h>

/*Директива #define определяет идентификатор и последовательность символов,
которые будут подставляться вместо идентификатора каждый раз, когда он встретится в исходном файле.*/
#define H_MIN    0
#define H_MAX    180
#define V_MIN    30
#define V_MAX    120
#define STEP     5
#define SETTLE   120 // Время стабилизации сервопривода перед замером (мс)
#define MAX_DIST 2400

// Объявление экземпляров классов
VL53L1X sensor;
Servo servoH;
Servo servoV;

// Функция инициализации и конфигурации аппаратных ресурсов микроконтроллера
// Запускается один раз при включении платы или после ее перезагрузки
void setup()
{
  // Serial используется для передачи данных через последовательный порт Arduino

  // Окрываем последовательный порт
  Serial.begin(115200); //Установка соединения на скорости передачи данных 115200 бит/сек

  // Указываем выводы к которым подключены севроприводы
  servoH.attach(9);
  servoV.attach(10);

  // Устанавливаем сервопривода в начальное положение
  servoH.write(H_MIN);
  servoV.write(V_MIN);

  delay(600);

  Wire.begin();// Инициализируем библиотеку Wire и подключается к шине I2C как ведущий (мастер).
  Wire.setClock(400000); // Устанавливаем тактовую частоту обмена данными по I2C интерфейсу.

  if (!sensor.init())
  {
    Serial.println(F("ERROR: VL53L1X not found!"));
    while (1); // Останавливаем выполнение — без датчика сканировать нельзя
  }

  sensor.setTimeout(500);
  sensor.setDistanceMode(VL53L1X::Long); // расширенный диапазон до ~4м
  sensor.setMeasurementTimingBudget(33000);// 33 мс — баланс точности и скорости

  Serial.println(F("READY — send S to scan"));
}

//
void loop()
{
  if (Serial.available()) // Проверка числа байтов доступных для считывания
  {
    char c = Serial.read();
    if (c == 'S')
      doScan();
  }
}

void doScan()
{
  Serial.println(F("START"));
  bool dir = true; // true = слева направо, false = справа налево (змейка)

  for (int v = V_MIN; v <= V_MAX; v += STEP)
  {
    servoV.write(v); // Поворачиваем сервопривод на заданный угол
    delay(SETTLE);

    int h     = dir ? H_MIN : H_MAX;
    int hEnd  = dir ? H_MAX : H_MIN;
    int hStep = dir ? STEP  : -STEP;

    while (dir ? (h <= hEnd) : (h >= hEnd))
    {
      servoH.write(h); // Поворот горизонтального сервопривода
      delay(SETTLE);

      uint16_t d = sensor.readRangeSingleMillimeters(); // VL53L1X: возвращает расстояние в мм

      if (!sensor.timeoutOccurred() && d > 0 && d < MAX_DIST)
      {
        // Формат: горизонтальный угол, вертикальный угол, расстояние мм
        Serial.print(h);
        Serial.print(',');
        Serial.print(v);
        Serial.print(',');
        Serial.println(d);
      }

      h += hStep;
    }

    dir = !dir; // меняем направление горизонтального прохода
  }

  // Возврат в исходное положение
  servoH.write((H_MIN + H_MAX) / 2);
  servoV.write(V_MIN);

  Serial.println(F("END"));
}
