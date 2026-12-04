import re, sys

p = "android/app/src/main/AndroidManifest.xml"
s = open(p, encoding="utf-8").read()

# имя приложения
s = re.sub(r'android:label="[^"]*"', 'android:label="Расписание АлтГТУ"', s, count=1)

# разрешение INTERNET
if "android.permission.INTERNET" not in s:
    s = s.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)

extra = ""
if "ScheduleWidgetProvider" not in s:
    extra += '''
        <receiver android:name="ru.altstu.altstu_schedule.ScheduleWidgetProvider"
            android:exported="true"
            android:label="Расписание АлтГТУ">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                android:resource="@xml/schedule_widget_info"/>
        </receiver>
'''
s = s.replace("</application>", extra + "    </application>", 1)

# для открытия ссылок через url_launcher (Android 11+)
if "<queries>" not in s:
    s = s.replace("</manifest>", '''    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
    </queries>
</manifest>''', 1)

open(p, "w", encoding="utf-8").write(s)
print(s)
