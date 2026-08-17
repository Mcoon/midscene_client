import { describe, expect, it } from 'vitest';
import { taskErrorText } from '../src/components/detail-side/error-output';

describe('taskErrorText', () => {
  it('shows the user-facing error message without appending the stack', () => {
    const task = {
      errorMessage: 'Assertion failed: button should be visible',
      errorStack:
        'Error: Assertion failed: button should be visible\n    at ScriptPlayer.playFlowItem',
    };

    expect(taskErrorText(task)).toBe(
      'Assertion failed: button should be visible',
    );
  });

  it('falls back to Error.message when errorMessage is absent', () => {
    expect(taskErrorText({ error: new Error('runner failed') })).toBe(
      'runner failed',
    );
  });
});
