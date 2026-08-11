#pragma once

#include "SettingsGroup.h"

class EmbeddedTerminalSettings : public SettingsGroup
{
    Q_OBJECT

public:
    EmbeddedTerminalSettings(QObject* parent = nullptr);

    DEFINE_SETTING_NAME_GROUP()

    DEFINE_SETTINGFACT(terminal1AutoConnect)
    DEFINE_SETTINGFACT(terminal1Host)
    DEFINE_SETTINGFACT(terminal1Port)
    DEFINE_SETTINGFACT(terminal1Username)
    DEFINE_SETTINGFACT(terminal1Password)
    DEFINE_SETTINGFACT(terminal1QuickCommand)
    DEFINE_SETTINGFACT(terminal2AutoConnect)
    DEFINE_SETTINGFACT(terminal2Host)
    DEFINE_SETTINGFACT(terminal2Port)
    DEFINE_SETTINGFACT(terminal2Username)
    DEFINE_SETTINGFACT(terminal2Password)
    DEFINE_SETTINGFACT(terminal2QuickCommand)
};
