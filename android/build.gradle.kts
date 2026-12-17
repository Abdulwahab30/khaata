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
// ponytail: Android lint crashes on JDK 17 (List.removeLast); remove once Flutter uses JDK 21.
subprojects {
    pluginManager.withPlugin("com.android.base") {
        extensions.configure(com.android.build.api.dsl.CommonExtension::class.java) { lint.checkReleaseBuilds = false }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
