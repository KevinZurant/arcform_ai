/// Represents the player's primary shooting hand.
enum ShootingHand {
  right,
  left;

  String get apiValue => name;

  static ShootingHand fromApiValue(String? value) {
    return value == 'left' ? ShootingHand.left : ShootingHand.right;
  }
}
