import {invoke} from './core';
export async function open(options:unknown) { return invoke<string|null>('dialog_open',{options}); }
export async function save(options:unknown) { return invoke<string|null>('dialog_save',{options}); }
