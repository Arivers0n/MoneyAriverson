# Isolated unsigned device build

Use a separate application and widget identifier. Set the destination HTTPS URL in the unsigned app’s `VDServerURL` Info.plist key before signing. Keep the existing app installed. Check that the signed app and widget use only their own app group and that the configured server answers before signing in. The build workflow publishes only the owner-encrypted binary.
