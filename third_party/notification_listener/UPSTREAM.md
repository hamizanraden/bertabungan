Vendored from flutter_notification_listener_plus 1.4.0 on pub.dev under the Apache 2.0 license.
The Bertabungan copy filters events by the GoPay Android package before reading
notification payloads and removes the upstream debug log of event contents.
It also keeps the background Flutter engine separate from the screen's engine
and waits for the Dart callback before dispatching queued notifications. The
vendored Android module targets SDK 36 and does not request boot broadcasts or hold a wake lock.
