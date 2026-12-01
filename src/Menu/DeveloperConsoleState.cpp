#include "DeveloperConsoleState.h"
#include "../Accessibility/AccessibilityInput.h"
#include "../Accessibility/AccessibilityManager.h"
#include "../Engine/Action.h"
#include "../Engine/Game.h"
#include "../Engine/Options.h"
#include "../Interface/Text.h"
#include "../Interface/Window.h"
#include "../Mod/Mod.h"
#include "../Savegame/SavedGame.h"
#include <cctype>
#include <limits>

namespace OpenXcom
{

DeveloperConsoleState::DeveloperConsoleState()
{
	_screen = false;
	setInterface("baseNaming", false, _game->getSavedGame()->getSavedBattle());
	setAccessibilityTitle(tr("STR_CONSOLE_TITLE"));

	_window = new Window(this, 260, 96, 30, 52);
	_title = new Text(240, 16, 40, 60);
	_hint = new Text(240, 24, 40, 78);
	_input = new Text(240, 12, 40, 105);
	_result = new Text(240, 24, 40, 121);

	add(_window, "window", "baseNaming");
	add(_title, "text", "baseNaming");
	add(_hint, "text", "baseNaming");
	add(_input, "text", "baseNaming");
	add(_result, "text", "baseNaming");
	centerAllSurfaces();

	_window->setBackground(_game->getMod()->getSurface("BACK01.SCR"));
	_title->setBig();
	_title->setText(tr("STR_CONSOLE_TITLE"));
	_hint->setWordWrap(true);
	_hint->setText(tr("STR_CONSOLE_HINT"));
	_result->setWordWrap(true);
	renderInput();
}

bool DeveloperConsoleState::isToggleKey(const SDL_keysym &key)
{
	if (key.sym == SDLK_BACKQUOTE || key.unicode == '~') return true;
#ifdef _WIN32
	// SDL 1.2 may report a different symbol for this key in non-English layouts.
	return key.scancode == 41;
#else
	return false;
#endif
}

void DeveloperConsoleState::renderInput()
{
	_input->setText("> " + _command + "_");
}

void DeveloperConsoleState::execute()
{
	std::string command = _command;
	while (!command.empty() && std::isspace(static_cast<unsigned char>(command.front()))) command.erase(command.begin());
	while (!command.empty() && std::isspace(static_cast<unsigned char>(command.back()))) command.pop_back();
	std::string message;
	if (command == "scrooge")
	{
		SavedGame *save = _game->getSavedGame();
		const int64_t maximum = std::numeric_limits<int64_t>::max();
		const int64_t funds = save->getFunds();
		save->setFunds(funds > maximum - 1000000 ? maximum : funds + 1000000);
		message = tr("STR_CONSOLE_SCROOGE");
	}
	else if (command == "phoenix")
	{
		Options::phoenixMode = !Options::phoenixMode;
		message = tr(Options::phoenixMode ? "STR_CONSOLE_PHOENIX_ON" : "STR_CONSOLE_PHOENIX_OFF");
	}
	else
	{
		message = tr("STR_CONSOLE_UNKNOWN");
	}
	_command.clear();
	renderInput();
	_result->setText(message);
	_game->getAccessibility()->announce(message, true);
}

void DeveloperConsoleState::handle(Action *action)
{
	if (action->getDetails()->type != SDL_KEYDOWN) return;
	const SDLKey key = static_cast<SDLKey>(AccessibilityInput::getKey(action));
	if (key == SDLK_RETURN || key == SDLK_KP_ENTER)
	{
		execute();
		return;
	}
	if (key == SDLK_ESCAPE)
	{
		_game->popState();
		return;
	}
	if (key == SDLK_BACKSPACE)
	{
		if (!_command.empty()) _command.erase(_command.size() - 1);
	}
	else if (_command.size() < 32)
	{
		if (key >= SDLK_a && key <= SDLK_z) _command += static_cast<char>('a' + key - SDLK_a);
		else if (key >= SDLK_0 && key <= SDLK_9) _command += static_cast<char>('0' + key - SDLK_0);
		else if (key == SDLK_SPACE) _command += ' ';
		else return;
	}
	else return;
	renderInput();
	_game->getAccessibility()->announce(_command.empty() ? std::string(tr("STR_CONSOLE_EMPTY")) : std::string(tr("STR_CONSOLE_INPUT")) + ": " + _command, true);
}

}
