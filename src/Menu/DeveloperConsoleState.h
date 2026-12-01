#pragma once

#include "../Engine/State.h"
#include <string>

namespace OpenXcom
{

class Action;
class Text;
class Window;

/// An in-game command window available only when -console was passed.
class DeveloperConsoleState : public State
{
private:
	Window *_window;
	Text *_title, *_hint, *_input, *_result;
	std::string _command;

	void renderInput();
	void execute();
public:
	DeveloperConsoleState();
	void handle(Action *action) override;
	static bool isToggleKey(const SDL_keysym &key);
};

}
