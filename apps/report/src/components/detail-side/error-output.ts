import type { ExecutionTask } from '@midscene/core';

type TaskErrorFields = Partial<Pick<ExecutionTask, 'error' | 'errorMessage'>>;

export const taskErrorText = (
  task: TaskErrorFields | null | undefined,
): string => {
  if (!task) {
    return '';
  }

  if (task.errorMessage) {
    return task.errorMessage;
  }

  const { error } = task;
  if (!error) {
    return '';
  }

  if (typeof error === 'string') {
    return error;
  }

  if (
    typeof error === 'object' &&
    'message' in error &&
    typeof error.message === 'string'
  ) {
    return error.message;
  }

  try {
    return JSON.stringify(error, null, 2) || 'Unknown error';
  } catch {
    return String(error);
  }
};
