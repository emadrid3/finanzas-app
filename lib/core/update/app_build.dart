/// Marca de la compilación (segundos desde 1970), inyectada al desplegar con
/// `--dart-define=APP_BUILD=$(date +%s)`. 0 en desarrollo.
const appBuild = int.fromEnvironment('APP_BUILD');
