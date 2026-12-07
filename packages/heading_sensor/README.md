# heading_sensor

Kleines lokales Flutter-Plugin für Schluckspecht: liefert die Kompass-Richtung des Geräts.

- **Android:** fusionierter Rotation-Vector-Sensor (Fallback: Beschleunigung + Magnetometer), Missweisung via `GeomagneticField`.
- **iOS:** `CLLocationManager`-Heading (`trueHeading`, sobald Standortzugriff erlaubt ist).
