import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flame/events.dart';
import 'package:flame/components.dart';
import 'package:flame/particles.dart';
import 'package:flame_audio/flame_audio.dart';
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
  Hole? hole;
  GameManager? gameManager;
  
  @override
  Color backgroundColor() => Colors.grey;
  
  @override
  Future<void> onLoad() async {
    super.onLoad();
    
    // Ses dosyalarını önceden yükle
    await FlameAudio.audioCache.loadAll([
      'shoot.mp3',
      'hole_entry.mp3',
    ]);
    
    // Zemin oluştur
    add(RectangleComponent(
      size: Vector2(size.x, 40),
      position: Vector2(0, size.y - 40),
      paint: Paint()..color = Colors.brown,
    ));
    
    // GameManager ekle
    gameManager = GameManager();
    add(gameManager!);
    
    // Delik ekle (ekranın üst ortasında)
    hole = Hole(
      position: Vector2(size.x / 2 - 30, 50), // Merkezde, üstte
      gameRef: this,
    );
    add(hole!);
    
    // Basit beyaz top ekle
    simpleBall = SimpleBall(
      position: Vector2(size.x / 2, size.y / 2),
      gameRef: this,
    );
    add(simpleBall!);
    
    debugText = TextComponent(
      text: 'Güç: 0, Açı: 0°',
      position: Vector2(20, 80),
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
  
  @override
  bool onTapDown(TapDownEvent event) {
    // Undo butonuna tıklama kontrolü
    if (gameManager != null) {
      Vector2 tapPosition = event.localPosition;
      Vector2 undoButtonPosition = Vector2(20, size.y - 60);
      Vector2 undoButtonSize = Vector2(100, 30);
      
      // Undo buton alanı kontrolü
      if (tapPosition.x >= undoButtonPosition.x &&
          tapPosition.x <= undoButtonPosition.x + undoButtonSize.x &&
          tapPosition.y >= undoButtonPosition.y &&
          tapPosition.y <= undoButtonPosition.y + undoButtonSize.y) {
        
        if (gameManager!.canUndo()) {
          gameManager!.performUndo();
          return true;
        } else {
          print('Undo hakkı kalmadı veya kaydedilmiş durum yok!');
          return true;
        }
      }
      
      // Reset butonuna tıklama kontrolü
      Vector2 resetButtonPosition = Vector2(140, size.y - 60);
      Vector2 resetButtonSize = Vector2(60, 30);
      
      // Reset buton alanı kontrolü
      if (tapPosition.x >= resetButtonPosition.x &&
          tapPosition.x <= resetButtonPosition.x + resetButtonSize.x &&
          tapPosition.y >= resetButtonPosition.y &&
          tapPosition.y <= resetButtonPosition.y + resetButtonSize.y) {
        
        gameManager!.resetGame();
        return true;
      }
    }
    
    return false;
  }

}

class SimpleBall extends CircleComponent with HasGameRef<MyGame>, TapCallbacks, DragCallbacks {
  Vector2 velocity = Vector2.zero();
  final double bounceFactor = 0.85;
  final double friction = 0.985;
  bool isLaunched = false;
  bool isDragging = false;
  Vector2 initialPosition = Vector2.zero();
  Vector2 dragStartPosition = Vector2.zero();
  Vector2 totalDragOffset = Vector2.zero();
  double lastCollisionTime = 0;
  bool isShrinking = false;
  double originalRadius = 25;
  double shrinkSpeed = 100.0; // piksel/saniye
  
  SimpleBall({
    required Vector2 position,
    required MyGame gameRef,
  }) : super(
    radius: 25, // Büyütüldü
    position: position,
    paint: Paint()..color = Colors.white,
  ) {
    initialPosition = position.clone();
    originalRadius = radius;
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
      
      // Çekilme sesi çal
      FlameAudio.play('shoot.mp3', volume: 0.3);
      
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
        // Atış öncesi durumu kaydet
        if (gameRef.gameManager != null) {
          gameRef.gameManager!.saveUndoState();
        }
        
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
    
    // Küçülme animasyonu
    if (isShrinking) {
      radius -= shrinkSpeed * dt;
      if (radius <= 0) {
        radius = 0;
        // Topu oyundan kaldır ve game ref'i null yap
        gameRef.simpleBall = null;
        removeFromParent();
        return;
      }
    }
    
    if (isLaunched && !isShrinking) {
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
      
      // Hole gravitational pull etkisi
      if (gameRef.hole != null) {
        gameRef.hole!.applyGravitationalPull(this, dt);
      }
      
      // Hole çarpışma kontrolü
      _checkHoleCollision();
      
      // Durma ve tekrar çekilebilir hale getirme
      // Deliğe yakınsa daha düşük hızda durmasına izin ver
      double stopThreshold = 5.0;
      if (gameRef.hole != null) {
        Vector2 holeCenter = gameRef.hole!.position + Vector2(gameRef.hole!.radius, gameRef.hole!.radius);
        Vector2 ballCenter = position + Vector2(radius, radius);
        double distanceToHole = (holeCenter - ballCenter).length;
        if (distanceToHole <= gameRef.hole!.radius * 2) {
          stopThreshold = 2.0; // Deliğe yakınsa daha erken durmasın
        }
      }
      
      if (velocity.length < stopThreshold) {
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
        
        // Çarpışma cooldown kontrolü (0.1 saniye)
        double currentTime = DateTime.now().millisecondsSinceEpoch / 1000.0;
        if (distance < minDistance && distance > 0 && (currentTime - lastCollisionTime) > 0.1) {
          lastCollisionTime = currentTime;
          // Çarpışma gerçekleşti!
          Vector2 normal = (component.position - position).normalized();
          
          // Önce topları birbirinden kesin olarak ayır
          double overlapAmount = minDistance - distance;
          Vector2 separation = normal * (overlapAmount + 2); // +2 piksel ekstra mesafe
          position -= separation * 0.6;
          component.position += separation * 0.4;
          
          // Sadece toplar birbirine yaklaşıyorsa çarpışma uygula
          double relativeSpeed = velocity.dot(normal);
          if (relativeSpeed > 0) { // Sadece yaklaşma durumunda
            // Basitleştirilmiş çarpışma fiziği
            double mySpeed = velocity.length;
            
            // SimpleBall'u geri sıçrat
            velocity = -normal * mySpeed * 0.6 + velocity * 0.2;
            
            // TargetBall'u ileri it
            Vector2 targetVelocity = normal * mySpeed * 0.8;
            component.startMoving(targetVelocity);
            
            // Minimum hız garantisi (yapışmayı önlemek için)
            if (velocity.length < 20) {
              velocity = -normal * 20;
            }
          }
          
          // Ek güvenlik - topları daha da uzaklaştır
          Vector2 extraSeparation = normal * 3;
          position -= extraSeparation;
          component.position += extraSeparation;
          
          print('Çarpışma! SimpleBall hız: ${velocity.length.toStringAsFixed(1)}');
          break; // Bir çarpışma yeterli
        }
      }
    }
  }
  
  void _checkHoleCollision() {
    if (gameRef.hole != null) {
      if (gameRef.hole!.checkSimpleBallCollision(this)) {
        gameRef.hole!.onSimpleBallInHole(this);
      }
    }
  }
  
  void startShrinking() {
    isShrinking = true;
    velocity = Vector2.zero();
    isLaunched = false;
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
  double lastCollisionTime = 0;
  bool isShrinking = false;
  double originalRadius = 20;
  double shrinkSpeed = 80.0; // piksel/saniye
  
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
    
    // Küçülme animasyonu
    if (isShrinking) {
      radius -= shrinkSpeed * dt;
      if (radius <= 0) {
        radius = 0;
        // Topu oyundan kaldır
        removeFromParent();
        return;
      }
    }
    
    if (isMoving && !isShrinking) {
      // Sürtünme ile hızı azalt
      velocity *= friction;
      
      // Pozisyonu güncelle
      position.add(velocity * dt);
      
      // Diğer TargetBall'larla çarpışma kontrolü
      _checkOtherTargetBallCollisions();
      
      // Hole gravitational pull etkisi
      if (gameRef.hole != null) {
        gameRef.hole!.applyGravitationalPullTarget(this, dt);
      }
      
      // Hole çarpışma kontrolü
      _checkHoleCollision();
      
      // Duvar çarpışmaları
      // Sol kenar (topun merkezi + radius)
      if (position.x + radius <= radius) {
        velocity.x = -velocity.x * 0.85;
        position.x = 0;
      }
      // Sağ kenar (topun merkezi + radius)
      if (position.x + radius >= gameRef.size.x) {
        velocity.x = -velocity.x * 0.85;
        position.x = gameRef.size.x - radius * 2;
      }
      
      // Üst kenar (topun merkezi + radius)
      if (position.y + radius <= radius) {
        velocity.y = -velocity.y * 0.85;
        position.y = 0;
      }
      // Alt kenar (topun merkezi + radius)
      if (position.y + radius >= gameRef.size.y - 40) {
        velocity.y = -velocity.y * 0.85;
        position.y = gameRef.size.y - 40 - radius * 2;
      }
      
      // Çok yavaşladığında durdur
      // Deliğe yakınsa daha düşük hızda durmasına izin ver
      double stopThreshold = 5.0;
      if (gameRef.hole != null) {
        Vector2 holeCenter = gameRef.hole!.position + Vector2(gameRef.hole!.radius, gameRef.hole!.radius);
        Vector2 ballCenter = position + Vector2(radius, radius);
        double distanceToHole = (holeCenter - ballCenter).length;
        if (distanceToHole <= gameRef.hole!.radius * 2) {
          stopThreshold = 2.0; // Deliğe yakınsa daha erken durmasın
        }
      }
      
      if (velocity.length < stopThreshold) {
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

        // Çarpışma cooldown kontrolü (0.15 saniye)
        double currentTime = DateTime.now().millisecondsSinceEpoch / 1000.0;
        if (distance < minDistance && distance > 0 && 
            (currentTime - lastCollisionTime) > 0.15 && 
            (currentTime - component.lastCollisionTime) > 0.15) {
          lastCollisionTime = currentTime;
          component.lastCollisionTime = currentTime;
          
          // Çarpışma gerçekleşti!
          Vector2 normal = (component.position - position).normalized();
          
          // Her iki topun da hızını hesapla
          double mySpeed = velocity.length;
          double otherSpeed = component.velocity.length;
          
          // Gelişmiş elastik çarpışma fiziği
          double mass1 = 0.8; // Bu topun kütlesi
          double mass2 = 0.8; // Diğer topun kütlesi
          
          // Eğer diğer top durgunsa
          if (!component.isMoving) {
            // Momentum korunumu ile hesapla
            double v1 = velocity.dot(normal);
            double v2 = 0;

            double newV1 = ((mass1 - mass2) * v1 + 2 * mass2 * v2) / (mass1 + mass2);
            double newV2 = ((mass2 - mass1) * v2 + 2 * mass1 * v1) / (mass1 + mass2);

            Vector2 v1Perp = velocity - normal * v1;
            velocity = v1Perp + normal * newV1 * 0.85; // Enerji kaybı
  
            Vector2 newVelocity = normal * newV2 * 0.9;
            component.startMoving(newVelocity);
          } else {
            // Her iki top da hareket ediyorsa
            Vector2 relativeVelocity = velocity - component.velocity;
            double velocityAlongNormal = relativeVelocity.dot(normal);
            
            // Toplar birbirinden uzaklaşıyorsa çarpışma yok
            if (velocityAlongNormal > 0) break;
            
            // İyileştirilmiş elastik çarpışma
            double restitution = 0.8; // Sekme katsayısı
            Vector2 impulse = normal * velocityAlongNormal * restitution;
            velocity -= impulse * (mass2 / (mass1 + mass2));
            component.velocity += impulse * (mass1 / (mass1 + mass2));
          }

          // Topları birbirinden kesin olarak ayır
          double overlapAmount = minDistance - distance;
          // Ekstra mesafe ekle ki toplar tam olarak ayrılsın
          Vector2 separation = normal * (overlapAmount + 3) * 0.6; // +3 piksel ekstra
          position -= separation * 0.5;
          component.position += separation * 0.5;
          
          // Eğer hala çok yakınlarsa zorla uzaklaştır
          double newDistance = (position - component.position).length;
          if (newDistance < minDistance + 1) {
            Vector2 forceSeparation = normal * 5; // 5 piksel zorla ayrılma
            position -= forceSeparation;
            component.position += forceSeparation;
          }
          print('TargetBall çarpışması! Top ${ballNumber} vs Top ${component.ballNumber}');
          break; // Bir çarpışma yeterli
        }
      }
    }
  }
  
  void _checkHoleCollision() {
    if (gameRef.hole != null) {
      if (gameRef.hole!.checkTargetBallCollision(this)) {
        gameRef.hole!.onTargetBallInHole(this);
      }
    }
  }
  
  void startShrinking() {
    isShrinking = true;
    velocity = Vector2.zero();
    isMoving = false;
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

class Hole extends CircleComponent with HasGameRef<MyGame> {
  Hole({
    required Vector2 position,
    required MyGame gameRef,
  }) : super(
    radius: 30,
    position: position,
    paint: Paint()..color = Colors.black,
  );

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    
    // Dış siyah çember (delik)
    canvas.drawCircle(
      Offset(radius, radius),
      radius,
      Paint()..color = Colors.black,
    );
    
    // İç gölge efekti
    canvas.drawCircle(
      Offset(radius, radius),
      radius - 3,
      Paint()..color = const Color(0xFF111111),
    );
    
    // En içteki koyu alan
    canvas.drawCircle(
      Offset(radius, radius),
      radius - 6,
      Paint()..color = const Color(0xFF000000),
    );
  }
  
  bool checkSimpleBallCollision(SimpleBall ball) {
    double distance = (position + Vector2(radius, radius) - ball.position - Vector2(ball.radius, ball.radius)).length;
    return distance <= radius - 5; // Biraz içeri girmesi gerekiyor
  }
  
  bool checkTargetBallCollision(TargetBall ball) {
    double distance = (position + Vector2(radius, radius) - ball.position - Vector2(ball.radius, ball.radius)).length;
    return distance <= radius - 5; // Biraz içeri girmesi gerekiyor
  }
  
  void applyGravitationalPull(SimpleBall ball, double dt) {
    Vector2 holeCenter = position + Vector2(radius, radius);
    Vector2 ballCenter = ball.position + Vector2(ball.radius, ball.radius);
    Vector2 direction = holeCenter - ballCenter;
    double distance = direction.length;
    
    // Çekim etkisi mesafesi (delik yarıçapının 2 katı)
    double pullRange = radius * 2;
    
    if (distance <= pullRange && distance > radius - 5) {
      // Çekim kuvveti hesapla (mesafe azaldıkça artar)
      double pullStrength = (pullRange - distance) / pullRange;
      double gravityForce = pullStrength * 200.0; // Çekim kuvveti
      
      // Çekim yönünde kuvvet uygula
      Vector2 pullForce = direction.normalized() * gravityForce * dt;
      ball.velocity += pullForce;
      
      // Sürtünmeyi azalt (deliğe yaklaştıkça kaygan hale gelir)
      ball.velocity *= (1.0 - pullStrength * 0.1);
    }
  }
  
  void applyGravitationalPullTarget(TargetBall ball, double dt) {
    Vector2 holeCenter = position + Vector2(radius, radius);
    Vector2 ballCenter = ball.position + Vector2(ball.radius, ball.radius);
    Vector2 direction = holeCenter - ballCenter;
    double distance = direction.length;
    
    // Çekim etkisi mesafesi (delik yarıçapının 2 katı)
    double pullRange = radius * 2;
    
    if (distance <= pullRange && distance > radius - 5) {
      // Çekim kuvveti hesapla (mesafe azaldıkça artar)
      double pullStrength = (pullRange - distance) / pullRange;
      double gravityForce = pullStrength * 200.0; // Çekim kuvveti
      
      // Çekim yönünde kuvvet uygula
      Vector2 pullForce = direction.normalized() * gravityForce * dt;
      ball.velocity += pullForce;
      
      // Top hareket halinde değilse harekete geçir
      if (!ball.isMoving && pullStrength > 0.3) {
        ball.isMoving = true;
      }
      
      // Sürtünmeyi azalt (deliğe yaklaştıkça kaygan hale gelir)
      ball.velocity *= (1.0 - pullStrength * 0.1);
    }
  }
  
  void onSimpleBallInHole(SimpleBall ball) {
    print('Beyaz top deliğe düştü!');
    
    // Deliğe giriş sesi
    FlameAudio.play('hole_entry.mp3', volume: 0.6);
    
    // Partikül efekti oluştur
    _createHoleEntryParticles();
    
    // Beyaz top deliğe düştüğünde yapılacak işlemler
    // Topu deliğin merkezine çek
    ball.position = position + Vector2(radius - ball.radius, radius - ball.radius);
    // Küçülerek kaybolma animasyonunu başlat
    ball.startShrinking();
  }
  
  void onTargetBallInHole(TargetBall ball) {
    print('Turuncu top ${ball.ballNumber} deliğe düştü!');
    
    // Deliğe giriş sesi
    FlameAudio.play('hole_entry.mp3', volume: 0.6);
    
    // Partikül efekti oluştur
    _createHoleEntryParticles();
    
    // GameManager'a puan hesabını bildir
    if (gameRef.gameManager != null) {
      if (gameRef.gameManager!.isCorrectTarget(ball.ballNumber)) {
        gameRef.gameManager!.onCorrectBall();
      } else {
        gameRef.gameManager!.onWrongBall(ball.ballNumber);
      }
    }
    
    // Turuncu top deliğe düştüğünde yapılacak işlemler
    // Topu deliğin merkezine çek
    ball.position = position + Vector2(radius - ball.radius, radius - ball.radius);
    // Küçülerek kaybolma animasyonunu başlat
    ball.startShrinking();
  }
  
  void _createHoleEntryParticles() {
    final random = Random();
    final particleCount = 15;
    
    for (int i = 0; i < particleCount; i++) {
      final angle = (2 * pi * i) / particleCount + random.nextDouble() * 0.5;
      final speed = 50 + random.nextDouble() * 100;
      final velocity = Vector2(cos(angle) * speed, sin(angle) * speed);
      
      gameRef.add(
        ParticleSystemComponent(
          particle: AcceleratedParticle(
            position: position + Vector2(radius, radius),
            speed: velocity,
            acceleration: Vector2(0, 200), // Yerçekimi efekti
            child: CircleParticle(
              radius: 2 + random.nextDouble() * 3,
              paint: Paint()..color = Colors.yellow.withOpacity(0.8),
            ),
          ),
          position: Vector2.zero(),
        ),
      );
    }
  }
}

// Undo için pozisyon ve hız verileri
class UndoState {
  final Vector2 position;
  final Vector2 velocity;
  final bool isLaunched;
  
  UndoState(this.position, this.velocity, this.isLaunched);
}

class GameManager extends Component with HasGameRef<MyGame> {
  int currentTargetNumber = 1;
  double score = 0.0;
  double remainingTime = 60.0; // 60 saniye oyun süresi
  int undoCount = 3; // Maksimum 3 undo hakkı
  UndoState? lastSavedState;
  late TextComponent scoreText;
  late TextComponent timeText;
  late TextComponent targetText;
  late TextComponent undoText;
  late TextComponent resetText;
  
  @override
  Future<void> onLoad() async {
    super.onLoad();
    
    // Puan göstergesi
    scoreText = TextComponent(
      text: 'Puan: ${score.toStringAsFixed(1)}',
      position: Vector2(20, 20),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(scoreText);
    
    // Süre göstergesi
    timeText = TextComponent(
      text: 'Süre: ${remainingTime.toStringAsFixed(1)}s',
      position: Vector2(gameRef.size.x - 150, 20),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(timeText);
    
    // Hedef top numarası göstergesi
    targetText = TextComponent(
      text: 'Hedef: $currentTargetNumber',
      position: Vector2(gameRef.size.x / 2 - 50, 20),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.yellow,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(targetText);
    
    // Undo butonu
    undoText = TextComponent(
      text: 'Undo ($undoCount)',
      position: Vector2(20, gameRef.size.y - 60),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.orange,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(undoText);
    
    // Reset butonu
    resetText = TextComponent(
      text: 'Reset',
      position: Vector2(140, gameRef.size.y - 60),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.red,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    add(resetText);
  }
  
  @override
  void update(double dt) {
    super.update(dt);
    
    // Süre sayacı
    if (remainingTime > 0) {
      remainingTime -= dt;
      timeText.text = 'Süre: ${remainingTime.toStringAsFixed(1)}s';
      
      // Süre bittiğinde
      if (remainingTime <= 0) {
        remainingTime = 0;
        print('Oyun bitti! Final puanı: ${score.toStringAsFixed(1)}');
      }
    }
  }
  
  void onCorrectBall() {
    score += 10.0;
    currentTargetNumber++;
    if (currentTargetNumber > 8) {
      currentTargetNumber = 1; // Döngüye al
    }
    updateHUD();
    print('Doğru top! +10 puan. Sıradaki hedef: $currentTargetNumber');
  }
  
  void onWrongBall(int ballNumber) {
    double penalty = -0.5 * ballNumber;
    score += penalty;
    updateHUD();
    print('Yanlış top $ballNumber! $penalty puan cezası.');
  }
  
  void updateHUD() {
    scoreText.text = 'Puan: ${score.toStringAsFixed(1)}';
    targetText.text = 'Hedef: $currentTargetNumber';
    undoText.text = 'Undo ($undoCount)';
  }
  
  bool isCorrectTarget(int ballNumber) {
    return ballNumber == currentTargetNumber;
  }
  
  void saveUndoState() {
    if (gameRef.simpleBall != null) {
      SimpleBall ball = gameRef.simpleBall!;
      lastSavedState = UndoState(
        ball.position.clone(),
        ball.velocity.clone(),
        ball.isLaunched,
      );
      print('Atış öncesi durum kaydedildi');
    }
  }
  
  bool canUndo() {
    return undoCount > 0 && lastSavedState != null;
  }
  
  void performUndo() {
    if (!canUndo()) return;
    
    UndoState savedState = lastSavedState!;
    
    // Eğer top kaybolmuşsa yeniden oluştur
    if (gameRef.simpleBall == null) {
      gameRef.simpleBall = SimpleBall(
        position: savedState.position.clone(),
        gameRef: gameRef,
      );
      gameRef.add(gameRef.simpleBall!);
    }
    
    SimpleBall ball = gameRef.simpleBall!;
    
    // Topu eski duruma geri yükle
    ball.position = savedState.position.clone();
    ball.velocity = savedState.velocity.clone();
    ball.isLaunched = savedState.isLaunched;
    ball.isShrinking = false;
    ball.isDragging = false;
    ball.initialPosition = savedState.position.clone();
    ball.paint = Paint()..color = Colors.white;
    ball.radius = ball.originalRadius;
    
    // Undo hakkını azalt
    undoCount--;
    updateHUD();
    
    print('Undo yapıldı! Kalan hak: $undoCount');
  }
  
  void resetGame() {
    // İstatistikleri sıfırla
    currentTargetNumber = 1;
    score = 0.0;
    remainingTime = 60.0;
    undoCount = 3;
    lastSavedState = null;
    
    // HUD'u güncelle
    updateHUD();
    
    // Mevcut beyaz topu kaldır
    if (gameRef.simpleBall != null) {
      gameRef.simpleBall!.removeFromParent();
      gameRef.simpleBall = null;
    }
    
    // Mevcut hedef topları kaldır
    gameRef.children.whereType<TargetBall>().toList().forEach((ball) {
      ball.removeFromParent();
    });
    
    // Yeni beyaz top oluştur
    gameRef.simpleBall = SimpleBall(
      position: Vector2(gameRef.size.x / 2, gameRef.size.y / 2),
      gameRef: gameRef,
    );
    gameRef.add(gameRef.simpleBall!);
    
    // Hedef topları yeniden dağıt
    gameRef._addRandomTargetBalls();
    
    print('Oyun sıfırlandı!');
  }
}