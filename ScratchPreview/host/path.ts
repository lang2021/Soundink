export async function join(...parts:string[]) { return parts.join('/').replace(/\/+/g,'/'); }
