import java.util.Properties

plugins { id("com.android.application") }

// Los datos de Pulga en el proyecto de Firebase de Urcalab: ver README.md.
val firebase = Properties().apply {
    rootProject.file("firebase.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

android {
    namespace = "cl.urcalab.pulga"
    compileSdk = 36
    defaultConfig {
        applicationId = "cl.urcalab.pulga"
        minSdk = 26
        targetSdk = 36
        versionCode = 10
        versionName = "1.7.0"
        for (clave in listOf("applicationId", "apiKey", "projectId", "gcmSenderId")) {
            buildConfigField("String", "FIREBASE_" + clave.uppercase(), "\"${firebase.getProperty(clave, "")}\"")
        }
    }
    buildFeatures.buildConfig = true
    // La llave de subida de Urcalab, la misma de las otras apps. La pone ../tienda.sh desde 1Password.
    val llave = System.getenv("SUBIDA_JKS")
    if (llave != null) signingConfigs.create("subida") {
        storeFile = file(llave)
        storePassword = System.getenv("SUBIDA_CLAVE")
        keyAlias = System.getenv("SUBIDA_ALIAS")
        keyPassword = System.getenv("SUBIDA_CLAVE_ALIAS")
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            // Sin la llave de subida sirve para probar, no para publicar.
            signingConfig = signingConfigs.getByName(if (llave != null) "subida" else "debug")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    // Razas, vacunas y condiciones: los mismos del iPhone y del servidor.
    sourceSets["main"].resources.srcDir("../../comun")
    // Archivos de ejemplo que leen las pruebas de las dos apps.
    sourceSets["test"].resources.srcDir("../../ejemplos")
    packaging.resources.excludes += listOf("kotlin/**", "META-INF/**", "DebugProbesKt.bin")
    dependenciesInfo.includeInApk = false
}

// La única librería es la de notificaciones. Las otras son solo para las pruebas.
dependencies {
    implementation("com.google.firebase:firebase-messaging:25.0.1")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}
