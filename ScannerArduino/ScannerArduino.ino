#include <Wire.h>
#include <VL53L1X.h> 
#include <Servo.h>

#define H_MIN    0
#define H_MAX    180
#define V_MIN    30
#define V_MAX    120
#define STEP     5

//Время стабилизации
#define SETTLE   120

#define MAX_DIST 2400

VL53L1X sensor;
Servo servoH;
Servo servoV;

void setup() 
{
  Serial.begin(115200);

  servoH.attach(9);
  servoV.attach(10);

  servoH.write(H_MIN);
  servoV.write(V_MIN);

  delay(600);

  Wire.begin();

  if (!sensor.init()) 
  {
    Serial.println(F("ERROR: VL53L0X not found!"));
  }

  sensor.setTimeout(500);
  sensor.setMeasurementTimingBudget(20000);

  Serial.println(F("READY — send S to scan"));
}

void loop() 
{

  if (Serial.available()) 
  {
    char c = Serial.read();
    Serial.print(F("got: "));
    Serial.println(c);
  
    if (c == 'S')
    {
      doScan();
    }
  }
}

void doScan() 
{

  Serial.println(F("START"));
  bool dir = true;

  for (int v = V_MIN; v <= V_MAX; v += STEP)
  {
    servoV.write(v);
    delay(SETTLE);

    int h = dir ? H_MIN : H_MAX;
    int hEnd = dir ? H_MAX : H_MIN;
    int hStep = dir ? STEP  : -STEP;

    while (dir ? (h <= hEnd) : (h >= hEnd)) 
    {
      servoH.write(h);
      delay(SETTLE);

      uint16_t d = sensor.readRangeSingleMillimeters();


      if (!sensor.timeoutOccurred() && d > 0 && d < MAX_DIST)
       {
        Serial.print(h);
        Serial.print(',');
        Serial.print(v);
        Serial.print(',');
        Serial.println(d);
      }

      h += hStep;
    }

    dir = !dir;
  }

  servoH.write((H_MAX - H_MIN) / 2);
  servoV.write(V_MIN);

  Serial.println(F("END"));
}