enum ConnectivityResult { bluetooth, wifi, ethernet, mobile, none, vpn, other }
class Connectivity { Future<List<ConnectivityResult>> checkConnectivity() async => []; }