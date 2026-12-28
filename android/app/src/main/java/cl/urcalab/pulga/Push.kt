package cl.urcalab.pulga

import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * Notificaciones por Firebase, con el proyecto de las demás apps de Urcalab. Parte recién cuando hay
 * una manada: quien usa Pulga sin compartirla no necesita que Google sepa de su teléfono. Sin
 * firebase.properties la app funciona igual, sin notificaciones entre teléfonos.
 */
object Push {
    fun pedirDestino(app: App, listo: (String) -> Unit) {
        if (BuildConfig.FIREBASE_APPLICATIONID.isEmpty()) return
        if (FirebaseApp.getApps(app).isEmpty()) {
            FirebaseApp.initializeApp(
                app,
                FirebaseOptions.Builder().setApplicationId(BuildConfig.FIREBASE_APPLICATIONID)
                    .setApiKey(BuildConfig.FIREBASE_APIKEY).setProjectId(BuildConfig.FIREBASE_PROJECTID)
                    .setGcmSenderId(BuildConfig.FIREBASE_GCMSENDERID).build())
        }
        // Falla si el teléfono no tiene los servicios de Google; se intenta de nuevo al abrir.
        FirebaseMessaging.getInstance().token.addOnSuccessListener(listo)
    }
}

class Mensajes : FirebaseMessagingService() {
    override fun onNewToken(token: String) = app.telefono.destino(token)

    override fun onMessageReceived(m: RemoteMessage) {
        val (manada, id, contenido) = listOf("manada", "id", "contenido").map { m.data[it] }
        if (manada != null && id != null && contenido != null) app.telefono.llego(manada, id, contenido)
        // Corre fuera del hilo principal y Android le da unos segundos.
        app.pulga.sincronizar(RedPulga(8000))
    }
}
