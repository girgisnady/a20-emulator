#!/usr/bin/env python3
"""يقرا AndroidManifest.xml (اللي بيطلعه apkanalyzer) ويطبع:
LISTENER=pkg/.Service
ACCESSIBILITY=pkg/.Service
PERM=android.permission.X
"""
import sys
import xml.etree.ElementTree as ET

A = '{http://schemas.android.com/apk/res/android}'
NOTIF_ACTION = 'android.service.notification.NotificationListenerService'
NOTIF_PERM = 'android.permission.BIND_NOTIFICATION_LISTENER_SERVICE'
ACC_ACTION = 'android.accessibilityservice.AccessibilityService'
ACC_PERM = 'android.permission.BIND_ACCESSIBILITY_SERVICE'


def main():
    path, pkg = sys.argv[1], sys.argv[2]
    root = ET.parse(path).getroot()

    def comp(name):
        if not name:
            return None
        if name.startswith('.'):
            name = pkg + name
        elif '.' not in name:
            name = pkg + '.' + name
        if name.startswith(pkg + '.'):
            return pkg + '/' + name[len(pkg):]
        return name

    listeners, accessibility, perms = [], [], []
    for svc in root.findall('service'):
        acts = set()
        for f in svc.findall('intent-filter'):
            for a in f.findall('action'):
                acts.add(a.get(A + 'name') or '')
        perm = svc.get(A + 'permission') or ''
        c = comp(svc.get(A + 'name'))
        if not c:
            continue
        if NOTIF_ACTION in acts or perm == NOTIF_PERM:
            listeners.append(c)
        if ACC_ACTION in acts or perm == ACC_PERM:
            accessibility.append(c)
    for tag in ('uses-permission', 'uses-permission-sdk-23'):
        for p in root.findall(tag):
            n = p.get(A + 'name')
            if n:
                perms.append(n)

    for x in listeners:
        print('LISTENER=' + x)
    for x in accessibility:
        print('ACCESSIBILITY=' + x)
    for x in perms:
        print('PERM=' + x)


main()
