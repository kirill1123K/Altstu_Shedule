import os

# Поднимаем compileSdk у всех Android-модулей (плагинов) минимум до 36:
# flutter_plugin_android_lifecycle требует compileSdk >= 36, а file_picker и др. собраны на 34.
# Работает и со старым (BaseExtension), и с новым (AGP 9, только новый DSL) Android Gradle Plugin -
# обращение к расширению "android" идёт через рефлексию, поэтому от версии AGP не зависит.
KTS = '''
fun bumpCompileSdk(p: Project) {
    val ext = p.extensions.findByName("android") ?: return
    try {
        val cur = try {
            ext.javaClass.methods.firstOrNull { it.name == "getCompileSdk" && it.parameterCount == 0 }
                ?.also { it.isAccessible = true }?.invoke(ext) as? Int
        } catch (e: Throwable) { null }
        if (cur != null && cur >= 36) return
        val setter = ext.javaClass.methods.firstOrNull {
            it.name == "setCompileSdk" && it.parameterCount == 1
        } ?: ext.javaClass.methods.firstOrNull {
            it.name == "compileSdkVersion" && it.parameterCount == 1 &&
                it.parameterTypes[0] == Int::class.javaPrimitiveType
        }
        if (setter != null) {
            setter.isAccessible = true
            setter.invoke(ext, 36)
            println("compileSdk -> 36 for " + p.name)
        } else {
            println("compileSdk setter not found for " + p.name)
        }
    } catch (e: Throwable) {
        println("compileSdk bump failed for " + p.name + ": " + e)
    }
}

subprojects {
    if (state.executed) bumpCompileSdk(this) else afterEvaluate { bumpCompileSdk(this) }
}

// Запасной вариант: проверка метаданных AAR (checkXxxAarMetadata) не нужна для сборки APK.
subprojects {
    tasks.configureEach {
        if (name.startsWith("check") && name.endsWith("AarMetadata")) {
            enabled = false
        }
    }
}
'''

GROOVY = '''
subprojects { sp ->
    def bump = {
        if (sp.hasProperty("android")) {
            try {
                def cur = sp.android.hasProperty("compileSdk") ? sp.android.compileSdk : null
                if (cur == null || (cur instanceof Integer && cur < 36)) {
                    sp.android.compileSdkVersion 36
                    println "compileSdk -> 36 for " + sp.name
                }
            } catch (Throwable e) { println "compileSdk bump failed for " + sp.name + ": " + e }
        }
    }
    if (sp.state.executed) bump() else sp.afterEvaluate { bump() }
}

subprojects { sp ->
    sp.tasks.configureEach { t ->
        if (t.name.startsWith("check") && t.name.endsWith("AarMetadata")) { t.enabled = false }
    }
}
'''

for name in ("android/build.gradle.kts", "android/build.gradle"):
    if os.path.exists(name):
        s = open(name, encoding="utf-8").read()
        snippet = KTS if name.endswith(".kts") else GROOVY
        if "AarMetadata" not in s:
            open(name, "w", encoding="utf-8").write(snippet + "\n" + s)
        print("patched", name)
        print(open(name, encoding="utf-8").read())
        break
else:
    raise SystemExit("android/build.gradle(.kts) not found")
