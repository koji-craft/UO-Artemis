<?xml version="1.0" encoding="UTF-8"?>
<ModuleFile xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">

    <UiMod name="UO_ChatWindow" version="2.0" date="11/11/2026">
        <Author name="Artemis" email="" />
        <Description text="Artemis Pure-Lua Chat and System Log Window" />
        <Dependencies>
            <Dependency name="EA_ContextMenu" />
        </Dependencies>
        <Files>
            <File name="Source/ChatSettings.lua" />
        </Files>
        <OnInitialize>
            <CreateWindow name="ChatWindow" show="true" />
            <CreateWindow name="ChatFiltersWindow" show="false" />
            <CreateWindow name="ChatFontWindow" show="false" />
            <CreateWindow name="ChatOptionsWindow" show="false" />
            <CallFunction name="ChatWindow.EnsureVisibleAfterBoot" />
        </OnInitialize>
        <SavedVariables>
            <SavedVariable name="ChatSettings.ChannelColors" />
            <SavedVariable name="ChatWindow.Settings" />
        </SavedVariables>
    </UiMod>

</ModuleFile>
