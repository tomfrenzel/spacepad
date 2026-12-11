import 'display_model.dart';
import 'event_model.dart';

class DisplayDataModel {
  final String? qbicLedPassword;
  DisplayModel? display;
  List<EventModel> events;

  DisplayDataModel({
    this.qbicLedPassword,
    required this.display,
    required this.events,
  });

  factory DisplayDataModel.fromJson(Map<String, dynamic> data) {
    return DisplayDataModel(
      display: DisplayModel.fromJson(data['display']),
      qbicLedPassword: data['qbic_led_password'] as String?,
      events: (data['events'] as List)
          .map((e) => EventModel.fromJson(e))
          .toList(),
    );
  }

  factory DisplayDataModel.fromEventsJson(List data) {
    return DisplayDataModel(
      display: null,
      events: data
          .map((e) => EventModel.fromJson(e))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'display': display?.toJson(),
      'events': events.map((e) => e.toJson()).toList(),
    };
  }
}