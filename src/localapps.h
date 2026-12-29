#pragma once
#include <QVariantList>

namespace LocalApps {
QVariantList scan(const QString &home);
bool trash(const QString &home, const QVariantMap &confirmed);
}
