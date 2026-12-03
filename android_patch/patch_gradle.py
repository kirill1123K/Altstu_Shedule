import os

# РџРѕРґРЅРёРјР°РµРј compileSdk Сѓ РІСЃРµС… Android-РјРѕРґСѓР»РµР№ (РїР»Р°РіРёРЅРѕРІ) РјРёРЅРёРјСѓРј РґРѕ 36.
# (РїСЂРѕРІРµСЂРєР° AarMetadata РќР• РѕС‚РєР»СЋС‡Р°РµС‚СЃСЏ - С‚РѕР»СЊРєРѕ РїРѕРґРЅРёРјР°РµРј compileSdk)
KTS = '''
fun bumpCompileSdk(p: Project) {
    val ext = p.extensions.findByName("android") ?: return
    try {
        fun cur(): Int? = try {
            ext.javaClass.methods.firstOrNull { it.name == "getCompileSdk" && it.parameterCount == 0 }
                ?.also { it.isAccessible = true }?.invoke(ext) as? Int
        } catch (e: Throwable) { null }
        val before = cur()
        if (before != null && before >= 36) return
        val setter = ext.javaClass.methods.firstOrNull {
            it.name == "setCompileSdk" && it.parameterCount == 1
        } ?: ext.javaClass.methods.firstOrNull {
            it.name == "compileSdkVersion" && it.parameterCount == 1 &&
                it.parameterTypes[0] == Int::class.javaPrimitiveType
        }
        if (setter != null) {
            setter.isAccessible = true
            setter.invoke(ext, 36)
            println("compileSdk " + before + " -> " + cur() + " for " + p.name)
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
'''

GROOVY = '''
subprojects { sp ->
    def bump = {
        if (sp.hasProperty("android")) {
            try {
                def cur = sp.android.hasProperty("compileSdk") ? sp.android.compileSdk : null
                if (cur == null || (cur instanceof Integer && cur < 36)) {
                    sp.android.compileSdkVersion 36
                    println "compileSdk " + cur + " -> 36 for " + sp.name
                }
            } catch (Throwable e) { println "compileSdk bump failed for " + sp.name + ": " + e }
        }
    }
    if (sp.state.executed) bump() else sp.afterEvaluate { bump() }
}
'''

for name in ("android/build.gradle.kts", "android/build.gradle"):
    if os.path.exists(name):
        s = open(name, encoding="utf-8").read()
        snippet = KTS if name.endswith(".kts") else GROOVY
        if "bumpCompileSdk" not in s and "compileSdk " + "-> 36" not in s:
            marker = "// AarMetadata: compileSdk bump\n" if name.endswith(".kts") else "// AarMetadata: compileSdk bump\n"
            open(name, "w", encoding="utf-8").write(marker + snippet + "\n" + s)
        print("patched", name)
        print(open(name, encoding="utf-8").read())
        break
else:
    raise SystemExit("android/build.gradle(.kts) not found")
