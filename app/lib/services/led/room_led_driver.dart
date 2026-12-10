enum RoomLedState {
  off(0, 0, 0),
  available(0, 255, 0),
  reserved(255, 0, 0),
  attention(255, 191, 0);

  const RoomLedState(this.red, this.green, this.blue);

  final int red;
  final int green;
  final int blue;
}

abstract interface class RoomLedDriver {
  /// Complete only when the device API accepts the write; throw on failure.
  Future<void> setState(RoomLedState state);
}
