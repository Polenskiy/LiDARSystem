import processing.serial.*;

// ─── Настройки ────────────────────────────────────────────────────────────────
// Индекс COM-порта Arduino в списке Serial.list() — поменяй если нужно
final int  PORT_INDEX = 0;
final int  BAUD_RATE  = 115200;
// Масштаб: мм → пиксели (1мм = 0.15px при окне 1000x700)
final float MM_TO_PX  = 0.15;
// ──────────────────────────────────────────────────────────────────────────────

Serial port;

// Состояния конечного автомата
final String ST_WAIT_READY = "WAIT_READY";
final String ST_IDLE       = "IDLE";
final String ST_SCANNING   = "SCANNING";
final String ST_DONE       = "DONE";

String state = ST_WAIT_READY;
boolean expectingCount = false; // следующая строка после START — число точек

// Облако точек [x, y, z]
float[][] pts;
int ptCount    = 0;
int ptTotal    = 0; // заявленное Arduino количество точек

// Управление камерой мышью
float camRotX =  0.4;
float camRotY =  0.0;
float camZoom =  1.0;
int   prevMX, prevMY;

void setup() {
  size(1000, 700, P3D);

  println("Доступные порты:");
  for (int i = 0; i < Serial.list().length; i++)
    println("  [" + i + "] " + Serial.list()[i]);

  port = new Serial(this, Serial.list()[PORT_INDEX], BAUD_RATE);
  port.bufferUntil('\n');

  textFont(createFont("Monospaced", 14));
  textSize(14);
  hint(ENABLE_DEPTH_SORT);
}

// ─── Главный цикл ─────────────────────────────────────────────────────────────

void draw() {
  background(15);

  // 3D-сцена
  if (ptCount > 0) {
    pushMatrix();
    translate(width / 2.0, height / 2.0, 0);
    scale(camZoom);
    rotateX(camRotX);
    rotateY(camRotY);
    drawAxes(150);
    drawPointCloud();
    popMatrix();
  }

  // HUD поверх 3D
  drawHUD();
}

// ─── Рендер облака точек ──────────────────────────────────────────────────────

void drawPointCloud() {
  strokeWeight(3);
  noFill();
  for (int i = 0; i < ptCount; i++) {
    float x = pts[i][0];
    float y = pts[i][1];
    float z = pts[i][2];
    float d = sqrt(x*x + y*y + z*z); // расстояние от начала координат

    // Цвет: близко — зелёный (#00FF50), далеко — красный (#FF3200)
    float t = constrain(d / (2400 * MM_TO_PX), 0, 1);
    stroke(lerpColor(color(0, 255, 80), color(255, 50, 0), t));
    point(x, y, z);
  }
}

// ─── Оси координат ───────────────────────────────────────────────────────────

void drawAxes(float len) {
  strokeWeight(1.5);
  stroke(220, 50, 50);  line(0,0,0, len,  0,    0);   // X
  stroke(50, 220, 50);  line(0,0,0,  0, -len,   0);   // Y (вверх)
  stroke(50, 80, 220);  line(0,0,0,  0,   0,  len);   // Z
}

// ─── HUD (поверх 3D) ─────────────────────────────────────────────────────────

void drawHUD() {
  hint(DISABLE_DEPTH_TEST);
  camera();
  noLights();
  noStroke();

  // Статус
  fill(220);
  text("Статус:  " + stateLabel(),  15, 25);
  text("Точек:   " + ptCount + (ptTotal > 0 ? " / " + ptTotal : ""), 15, 45);
  text("Управление:  ЛКМ — вращение  |  колесо — зум  |  R — сброс вида  |  S — старт скана", 15, height - 15);

  // Легенда цвета
  drawColorLegend(width - 160, height - 120);

  // Прогресс-бар во время скана
  if (state.equals(ST_SCANNING) && ptTotal > 0) {
    float progress = (float) ptCount / ptTotal;
    stroke(80);
    noFill();
    rect(15, 58, 300, 12);
    noStroke();
    fill(0, 200, 80);
    rect(15, 58, 300 * progress, 12);
    fill(220);
    text(nf(progress * 100, 0, 1) + "%", 322, 70);
  }

  hint(ENABLE_DEPTH_TEST);
}

void drawColorLegend(float x, float y) {
  int steps = 80;
  noStroke();
  for (int i = 0; i < steps; i++) {
    float t = (float) i / steps;
    fill(lerpColor(color(0, 255, 80), color(255, 50, 0), t));
    rect(x + i * (100.0 / steps), y, 100.0 / steps + 1, 12);
  }
  fill(180);
  text("0 мм",     x,          y + 26);
  text("2400 мм",  x + 60,     y + 26);
}

String stateLabel() {
  switch (state) {
    case ST_WAIT_READY: return "Ожидание Arduino...";
    case ST_IDLE:       return "Готов. Нажмите S";
    case ST_SCANNING:   return "Сканирование...";
    case ST_DONE:       return "Завершено (" + ptCount + " точек)";
    default:            return state;
  }
}

// ─── Приём данных из Serial ───────────────────────────────────────────────────

void serialEvent(Serial p) {
  String raw = p.readStringUntil('\n');
  if (raw == null) return;
  String line = trim(raw);
  if (line.length() == 0) return;

  // Arduino готово к работе
  if (line.startsWith("READY")) {
    state = ST_IDLE;
    return;
  }

  // Начало скана
  if (line.equals("START")) {
    ptCount = 0;
    ptTotal = 0;
    pts = null;
    state = ST_SCANNING;
    expectingCount = true;
    return;
  }

  // Конец скана
  if (line.equals("END")) {
    state = ST_DONE;
    return;
  }

  if (state.equals(ST_SCANNING)) {

    // Первая строка после START — число точек
    if (expectingCount) {
      int n = int(line);
      if (n > 0) {
        ptTotal = n;
        pts = new float[ptTotal][3];
      }
      expectingCount = false;
      return;
    }

    // Точка: h,v,d
    if (line.contains(",")) {
      String[] parts = split(line, ',');
      if (parts.length == 3) {
        float hDeg = float(parts[0]);
        float vDeg = float(parts[1]);
        float d    = float(parts[2]) * MM_TO_PX;

        float h = radians(hDeg);
        float v = radians(vDeg);

        // Сферические → Декартовы (Y направлен вверх)
        float x =  d * cos(v) * cos(h);
        float y = -d * sin(v);
        float z =  d * cos(v) * sin(h);

        // Динамическое расширение массива если Arduino не прислал счётчик
        if (pts == null || ptCount >= pts.length) {
          float[][] tmp = new float[ptCount + 512][3];
          if (pts != null) arrayCopy(pts, tmp);
          pts = tmp;
        }

        pts[ptCount][0] = x;
        pts[ptCount][1] = y;
        pts[ptCount][2] = z;
        ptCount++;
      }
    }
  }
}

// ─── Управление клавиатурой и мышью ──────────────────────────────────────────

void keyPressed() {
  if (key == 'S' || key == 's') {
    if (state.equals(ST_IDLE) || state.equals(ST_DONE)) {
      ptCount = 0;
      ptTotal = 0;
      pts = null;
      state = ST_SCANNING;
      port.write('S');
    }
  }
  if (key == 'R' || key == 'r') {
    camRotX = 0.4;
    camRotY = 0.0;
    camZoom = 1.0;
  }
}

void mousePressed() {
  prevMX = mouseX;
  prevMY = mouseY;
}

void mouseDragged() {
  camRotY += (mouseX - prevMX) * 0.01;
  camRotX += (mouseY - prevMY) * 0.01;
  prevMX = mouseX;
  prevMY = mouseY;
}

void mouseWheel(MouseEvent e) {
  camZoom *= (e.getCount() > 0) ? 0.93 : 1.07;
  camZoom  = constrain(camZoom, 0.05, 20.0);
}
