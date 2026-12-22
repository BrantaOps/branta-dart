enum BrantaEnvironment {
  staging('https://api.staging.branta.pro'),
  production('https://api.branta.pro'),
  localhost('http://localhost:3000');

  const BrantaEnvironment(this.url);
  final String url;
}
