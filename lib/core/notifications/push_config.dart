/// Clave pública VAPID de los avisos con la app cerrada (Web Push). Es pública a
/// propósito; la privada vive solo como secreto VAPID_PRIVATE_KEY del repositorio
/// privado de datos, donde corre tool/avisos/avisos.yml.
const vapidPublicKey = 'BHSqGvBd66z_L4WK04dEFB_3UjUlQy4buyL8hVsQAsKmuw4Y4PCcajLQKVoNlQUNMAgnRyYAB73h0StavdZmDPE';

/// Archivo del repositorio de datos con los dispositivos suscritos.
const subscriptionsPath = 'suscripciones.json';
