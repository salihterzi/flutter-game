import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flame/events.dart';
import 'package:flame/components.dart';
import 'dart:math';

void main() {
  runApp(GameApp());
}

class GameApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Game',
      home: Scaffold(
        body: SafeArea(
          child: GameWidget<MyGame>.controlled(gameFactory: MyGame.new),
        ),
      ),
      debugShowCheckedModeBanner: false,
    );
  }
}

class MyGame extends FlameGame with HasKeyboardHandlerComponents, TapCallbacks, DragCallbacks {
  late TextComponent debugText;
  SimpleBall? simpleBall;
  
  @override
  Color backgroundColor() => Colors.grey;
  
  @override
  Future<void> onLoad() async {
    super.onLoad();
    
    // Zemin oluştur
    add(RectangleComponent(
      size: Vector2(size.x, 40),
      position: Vector2(0, size.y - 40),
      paint: Paint()..color = Colors.brown,
    ));
    
    // Basit beyaz top ekle
    simpleBall = SimpleBall(
      position: Vector2(size.x / 2, size.y / 2),
      gameRef: this,
    );
    add(simpleBall!);
    
    debugText = TextComponent(
      text: 'Güç: 0, Açı: 0°',
      position: Vector2(20, 50),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
        ),
      ),
    );
    add(debugText);
    
    // Rastgele hedef toplar ekle
    _addRandomTargetBalls();
  }
  
  void _addRandomTargetBalls() {
    final random = Random();
    List<Vector2> positions = [];
    const double ballRadius = 20;
    const double minDistance = ballRadius * 2 + 2; // Minimum mesafe (çaplar + 2px)
    
    for (int i = 1; i <= 8; i++) {
      Vector2 newPosition;
      int attempts = 0;
      const int maxAttempts = 100;
      
      do {
        // Rastgele pozisyon (üst yarı ekran, kenarlardan uzak)
        double x = ballRadius + 10 + random.nextDouble() * (size.x - 2 * ballRadius - 20);
        double y = 50 + ballRadius + random.nextDouble() * (size.y / 2 - ballRadius - 50);
        newPosition = Vector2(x, y);
        attempts++;
        
        // Maksimum deneme sayısına ulaşıldıysa zorla yerleştir
        if (attempts >= maxAttempts) {
          break;
        }
      } while (_isPositionTooClose(newPosition, positions, minDistance));
      
      positions.add(newPosition);
      
      add(TargetBall(
        position: newPosition,
        ballNumber: i,
        gameRef: this,
      ));
    }
  }
  
  bool _isPositionTooClose(Vector2 newPosition, List<Vector2> existingPositions, double minDistance) {
    for (Vector2 existingPosition in existingPositions) {
      if ((newPosition - existingPosition).length < minDistance) {
        return true;
      }
    }
    return false;
  }

  void updateDebugInfo(double power, double angle) {
    debugText.text = 'Güç: ${power.toStringAsFixed(1)}, Açı: ${angle.toStringAsFixed(1)}°';
  }

}

class SimpleBall extends CircleComponent with HasGameRef<MyGame>, TapCallbacks, DragCallbacks {
  Vector2 velocity = Vector2.zero();
  final double bounceFactor = 0.7;
  final double friction = 0.98;
  bool isLaunched = false;
  bool isDragging = false;
  Vector2 initialPosition = Vector2.zero();
  Vector2 dragStartPosition = Vector2.zero();
  Vector2 totalDragOffset = Vector2.zero();
  
  SimpleBall({
    required Vector2 position,
    required MyGame gameRef,
  }) : super(
    radius: 25, // Büyütüldü
    position: position,
    paint: Paint()..color = Colors.white,
  ) {
    initialPosition = position.clone();
  }
  
  @override
  bool onTapDown(TapDownEvent event) {
    print('SimpleBall.onTapDown çağrıldı!');
    // event.localPosition top bileşenine göre relative pozisyon veriyor
    Vector2 relativeTapPos = event.localPosition;
    // Topun merkezi artık (radius, radius) konumunda
    Vector2 center = Vector2(radius, radius);
    double distance = (relativeTapPos - center).length; // Topun merkezinden uzaklık
    print('Relative Tap: $relativeTapPos, Merkez: $center, Mesafe: $distance, Radius: $radius');
    
    // Topun sınırları + biraz tolerans ile yakalama (daha toleranslı)
    // Top durmak üzereyse veya hiç fırlatılmamışsa yakalama izni ver
    bool canGrab = !isLaunched || (isLaunched && velocity.length < 30);
    if (distance <= radius + 15 && canGrab) {
      isDragging = true;
      dragStartPosition = position.clone(); // Global pozisyon
      totalDragOffset = Vector2.zero();
      paint = Paint()..color = Colors.yellow;
      // Eğer top hareket ediyorsa durdur
      if (isLaunched) {
        velocity = Vector2.zero();
        isLaunched = false;
        initialPosition = position.clone();
      }
      print('*** TOP YAKALANDI! Distance: ${distance.toStringAsFixed(1)}, Radius+15: ${radius + 15} ***');
      return true;
    }
    print('Top yakalanamadı, çok uzak');
    return false;
  }
  
  @override
  bool onDragUpdate(DragUpdateEvent event) {
    print('onDragUpdate çağrıldı - isDragging: $isDragging, isLaunched: $isLaunched');
    if (isDragging) {
      // Toplam drag offset'i hesapla
      totalDragOffset += event.localDelta;
      
      // Güncel pozisyonu hesapla
      Vector2 currentDragPos = dragStartPosition + totalDragOffset;
      
      // Maksimum 100 piksel çekilme sınırlaması
      Vector2 direction = currentDragPos - initialPosition;
      double maxDistance = 100;
      
      if (direction.length > maxDistance) {
        direction = direction.normalized() * maxDistance;
        currentDragPos = initialPosition + direction;
      }
      
      position = currentDragPos;
      
      // Debug bilgileri
      double power = (direction.length / maxDistance) * 100;
      double angle = (atan2(direction.y, direction.x) * 180 / pi);
      game.updateDebugInfo(power, angle);
      
      print('*** ÇEKİLİYOR - Toplam offset: ${totalDragOffset.length.toStringAsFixed(1)}, Mesafe: ${direction.length.toStringAsFixed(1)}, Güç: ${power.toStringAsFixed(1)} ***');
      
      return true;
    }
    return false;
  }
  
  @override
  bool onDragEnd(DragEndEvent event) {
    if (isDragging) {
      isDragging = false;
      
      // Fırlatma vektörü (çekilme yönünün TAMAMEN tersi)
      Vector2 dragDirection = position - initialPosition; // Çekilme yönü
      Vector2 launchDirection = -dragDirection; // Tam ters yön
      double maxDistance = 100; // Maksimum mesafe 100 piksel
      double power = (launchDirection.length / maxDistance) * 100; // 0-100 arası güç
      
      // Topu fırlat
      if (launchDirection.length > 5) { // Minimum çekilme mesafesi
        // Hızı beş katına çıkar
        double baseSpeed = 25; // Temel hız artırıldı (5 → 25)
        velocity = launchDirection.normalized() * power * baseSpeed;
        isLaunched = true;
        print('Fırlatıldı! Güç: ${power.toStringAsFixed(1)}, Hız: ${(power * baseSpeed).toStringAsFixed(1)}');
      }
      
      paint = Paint()..color = Colors.white;
      return true;
    }
    return false;
  }
  
  @override
  void update(double dt) {
    super.update(dt);
    
    if (isLaunched) {
      // Sürtünme
      velocity *= friction;
      
      // Pozisyon güncelle
      position.add(velocity * dt);
      
      // Duvar çarpışmaları
      // Sol kenar (topun merkezi + radius)
      if (position.x + radius <= radius) {
        velocity.x = -velocity.x * bounceFactor;
        position.x = 0;
      }
      // Sağ kenar (topun merkezi + radius)
      if (position.x + radius >= gameRef.size.x) {
        velocity.x = -velocity.x * bounceFactor;
        position.x = gameRef.size.x - radius * 2;
      }
      
      // Üst kenar (topun merkezi + radius)
      if (position.y + radius <= radius) {
        velocity.y = -velocity.y * bounceFactor;
        position.y = 0;
      }
      // Alt kenar (topun merkezi + radius)
      if (position.y + radius >= gameRef.size.y - 40) {
        velocity.y = -velocity.y * bounceFactor;
        position.y = gameRef.size.y - 40 - radius * 2;
      }
      
      // TargetBall çarpışma kontrolü
      _checkTargetBallCollisions();
      
      // Durma ve tekrar çekilebilir hale getirme
      if (velocity.length < 5) {
        velocity = Vector2.zero();
        isLaunched = false; // Artık tekrar çekilebilir
        initialPosition = position.clone(); // Yeni başlangıç noktası
        print('Top durdu - tekrar çekilebilir hale geldi');
      }
    }
  }
  
  void _checkTargetBallCollisions() {
    // Oyundaki tüm TargetBall'ları kontrol et
    for (final component in gameRef.children) {
      if (component is TargetBall) {
        double distance = (position - component.position).length;
        double minDistance = radius + component.radius;
        
        if (distance < minDistance && distance > 0) {
          // Çarpışma gerçekleşti!
          Vector2 normal = (component.position - position).normalized();
          
          // SimpleBall'un hızını 1/4'e düşür ve yönünü değiştir
          velocity = -normal * velocity.length * 0.25;
          
          // TargetBall'a hızın 3/4'ünü ver
          Vector2 targetVelocity = normal * velocity.length * 3;
          component.startMoving(targetVelocity);
          
          // Topları birbirinden ayır (overlap'i düzelt)
          Vector2 separation = normal * (minDistance - distance) * 0.5;
          position -= separation;
          component.position += separation;
          
          print('Çarpışma! SimpleBall hız: ${velocity.length.toStringAsFixed(1)}, TargetBall hız: ${targetVelocity.length.toStringAsFixed(1)}');
          break; // Bir çarpışma yeterli
        }
      }
    }
  }
  
  @override
  void render(Canvas canvas) {
    super.render(canvas);
    
    // Siyah çerçeve - topun merkezinde
    canvas.drawCircle(
      Offset(radius, radius),
      radius - 1,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    
    // Mavi merkez noktası
    canvas.drawCircle(
      Offset(radius, radius),
      3,
      Paint()..color = Colors.blue,
    );
    
    // Çekilme çizgisi - topun merkezinden başlar
    if (isDragging) {
      canvas.drawLine(
        Offset(radius, radius), // Topun merkezi
        (initialPosition - position + Vector2(radius, radius)).toOffset(), // Çekilme vektörü
        Paint()
          ..color = Colors.red.withOpacity(0.7)
          ..strokeWidth = 4,
      );
    }
  }
}

class ProjectileBall extends CircleComponent with HasGameRef<MyGame> {
  Vector2 velocity = Vector2.zero();
  final double bounceFactor = 0.7; // Sekme faktörü
  final double friction = 0.98; // Sürtünme katsayısı (yüksek = az sürtünme)
  bool isLaunched = false;
  
  ProjectileBall({
    required Vector2 position,
    required MyGame gameRef,
  }) : super(
    radius: 12,
    position: position,
    paint: Paint()..color = Colors.white,
  );
  
  void launch(Vector2 initialVelocity) {
    velocity = initialVelocity;
    isLaunched = true;
  }
  
  @override
  void update(double dt) {
    super.update(dt);
    
    // Sadece fırlatıldıktan sonra fizik uygula
    if (!isLaunched) return;
    
    // Sürtünme ile hızı azalt (her frame)
    velocity *= friction;
    
    // Pozisyonu güncelle
    position.add(velocity * dt);
    
    // Alt kenar çarpışması
    if (position.y + radius >= gameRef.size.y - 40) {
      position.y = gameRef.size.y - 40 - radius;
      velocity.y = -velocity.y * bounceFactor;
    }
    
    // Sol kenar çarpışması
    if (position.x - radius <= 0) {
      position.x = radius;
      velocity.x = -velocity.x * bounceFactor;
    }
    
    // Sağ kenar çarpışması  
    if (position.x + radius >= gameRef.size.x) {
      position.x = gameRef.size.x - radius;
      velocity.x = -velocity.x * bounceFactor;
    }
    
    // Üst kenar çarpışması
    if (position.y - radius <= 0) {
      position.y = radius;
      velocity.y = -velocity.y * bounceFactor;
    }
    
    // Çok yavaşladığında durdur (optimizasyon)
    if (velocity.length < 10) {
      velocity = Vector2.zero();
    }
  }
  
  @override
  void render(Canvas canvas) {
    super.render(canvas);
    
    // Siyah çerçeve
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
}


class TargetBall extends CircleComponent with HasGameRef<MyGame> {
  final int ballNumber;
  late TextComponent numberText;
  Vector2 velocity = Vector2.zero();
  final double friction = 0.98;
  bool isMoving = false;
  
  TargetBall({
    required Vector2 position,
    required this.ballNumber,
    required MyGame gameRef,
  }) : super(
    radius: 20,
    position: position,
    paint: Paint()..color = Colors.orange,
  );

  @override
  Future<void> onLoad() async {
    super.onLoad();
    
    // Topun merkezinde numara (beyaz yazı)
    numberText = TextComponent(
      text: '$ballNumber',
      position: Vector2(radius, radius),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    numberText.anchor = Anchor.center;
    add(numberText);
  }
  
  void startMoving(Vector2 initialVelocity) {
    velocity = initialVelocity;
    isMoving = true;
  }
  
  @override
  void update(double dt) {
    super.update(dt);
    
    if (isMoving) {
      // Sürtünme ile hızı azalt
      velocity *= friction;
      
      // Pozisyonu güncelle
      position.add(velocity * dt);
      
      // Diğer TargetBall'larla çarpışma kontrolü
      _checkOtherTargetBallCollisions();
      
      // Duvar çarpışmaları
      // Sol kenar (topun merkezi + radius)
      if (position.x + radius <= radius) {
        velocity.x = -velocity.x * 0.7;
        position.x = 0;
      }
      // Sağ kenar (topun merkezi + radius)
      if (position.x + radius >= gameRef.size.x) {
        velocity.x = -velocity.x * 0.7;
        position.x = gameRef.size.x - radius * 2;
      }
      
      // Üst kenar (topun merkezi + radius)
      if (position.y + radius <= radius) {
        velocity.y = -velocity.y * 0.7;
        position.y = 0;
      }
      // Alt kenar (topun merkezi + radius)
      if (position.y + radius >= gameRef.size.y - 40) {
        velocity.y = -velocity.y * 0.7;
        position.y = gameRef.size.y - 40 - radius * 2;
      }
      
      // Çok yavaşladığında durdur
      if (velocity.length < 5) {
        velocity = Vector2.zero();
        isMoving = false;
      }
    }
  }
  
  void _checkOtherTargetBallCollisions() {
    // Oyundaki diğer TargetBall'ları kontrol et
    for (final component in gameRef.children) {
      if (component is TargetBall && component != this) {
        double distance = (position - component.position).length;
        double minDistance = radius + component.radius;
        
        if (distance < minDistance && distance > 0) {
          // Çarpışma gerçekleşti!
          Vector2 normal = (component.position - position).normalized();
          
          // Her iki topun da hızını hesapla
          double mySpeed = velocity.length;
          double otherSpeed = component.velocity.length;
          
          // Eğer diğer top hareket etmiyorsa, ona hızımın 3/4'ünü ver
          if (!component.isMoving) {
            Vector2 newVelocity = normal * mySpeed * 0.75;
            component.startMoving(newVelocity);
            // Kendi hızımı 1/4'e düşür ve yönünü değiştir
            velocity = -normal * mySpeed * 0.25;
          } else {
            // Her iki top da hareket ediyorsa elastik çarpışma yap
            Vector2 relativeVelocity = velocity - component.velocity;
            double velocityAlongNormal = relativeVelocity.dot(normal);
            
            // Toplar birbirinden uzaklaşıyorsa çarpışma yok
            if (velocityAlongNormal > 0) break;
            
            // Hız transferi (basit elastik çarpışma)
            Vector2 impulse = normal * velocityAlongNormal;
            velocity -= impulse;
            component.velocity += impulse;
          }

          // Topları birbirinden ayır (overlap'i düzelt)
          Vector2 separation = normal * (minDistance - distance) * 0.5;
          position -= separation;
          component.position += separation;
          print('TargetBall çarpışması! Top ${ballNumber} vs Top ${component.ballNumber}');
          break; // Bir çarpışma yeterli
        }
      }
    }
  }
 
  @override
  void render(Canvas canvas) {
    super.render(canvas);
 
    // Siyah çerçeve - topun merkezinde
    canvas.drawCircle(
      Offset(radius, radius),
      radius - 1,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    
    // Mavi merkez noktası
    canvas.drawCircle(
      Offset(radius, radius),
      3,
      Paint()..color = Colors.blue,
    );
  }
}