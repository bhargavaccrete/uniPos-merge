allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Old plugins (e.g. flutter_thermal_printer: compileSdk 33) compile against an
// SDK below what their AndroidX dependencies now require (34+). Raise only
// those to the app's compileSdk (Flutter's default, 36); targetSdk/minSdk are
// untouched. Must be registered BEFORE evaluationDependsOn below evaluates them.
subprojects {
    afterEvaluate {
        if (!plugins.hasPlugin("com.android.library")) return@afterEvaluate
        val android = extensions.findByName("android") ?: return@afterEvaluate
        val current =
            android.withGroovyBuilder { getProperty("compileSdk") } as? Int ?: 0
        if (current < 36) {
            android.withGroovyBuilder { setProperty("compileSdk", 36) }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
