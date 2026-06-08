allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Force every Android module up to compileSdk 36. opencv_dart 1.4.5 pins an old
// compileSdk (33) whose androidx deps now require 34+, failing
// :checkDebugAarMetadata. compileSdk only changes which APIs are compiled
// against — it does NOT affect minSdk or runtime.
//
// IMPORTANT: this block must come BEFORE the evaluationDependsOn block below, so
// the afterEvaluate hooks are registered before any project is force-evaluated
// (otherwise Gradle throws "project already evaluated").
subprojects {
    afterEvaluate {
        val androidExtension = extensions.findByName("android")
        if (androidExtension is com.android.build.gradle.BaseExtension) {
            androidExtension.compileSdkVersion(36)
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
