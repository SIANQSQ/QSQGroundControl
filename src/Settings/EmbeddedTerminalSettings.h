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
    DEFINE_SETTINGFACT(terminal2QuickCommandLabel1)
    DEFINE_SETTINGFACT(terminal2QuickCommandLabel2)
    DEFINE_SETTINGFACT(terminal2QuickCommand2)
    DEFINE_SETTINGFACT(terminal2QuickCommandLabel3)
    DEFINE_SETTINGFACT(terminal2QuickCommand3)
    DEFINE_SETTINGFACT(terminal2QuickCommandLabel4)
    DEFINE_SETTINGFACT(terminal2QuickCommand4)
    DEFINE_SETTINGFACT(terminal2QuickCommandLabel5)
    DEFINE_SETTINGFACT(terminal2QuickCommand5)
    DEFINE_SETTINGFACT(terminal2QuickCommandLabel6)
    DEFINE_SETTINGFACT(terminal2QuickCommand6)
};
