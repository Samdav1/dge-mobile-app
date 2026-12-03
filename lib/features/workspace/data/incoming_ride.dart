import 'workspace_api.dart';

Future<WorkspaceRow> readAssignedRideRequest(
  WorkspaceApi api,
  String id,
) async {
  final profile = await api.readOptional('drivers/me');
  if (profile?['license_status'] != 'verified') {
    throw const WorkspaceFailure('A verified driver profile is required.');
  }
  final viewer = await api.read('users/me');
  final userId = viewer?['id'];
  final driverId = profile?['id'];
  final trip = await api.read('drivers/trips/${Uri.encodeComponent(id)}');
  if (trip == null ||
      trip['id'] != id ||
      trip['status'] != 'pending' ||
      userId is! String ||
      userId == trip['rider_id'] ||
      (trip['driver_user_id'] != userId &&
          (driverId is! String || trip['driver_id'] != driverId))) {
    throw const WorkspaceFailure(
      'This ride request is no longer assigned to you.',
    );
  }
  return trip;
}
