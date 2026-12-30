import {invoke} from './core';
type Options={text?:string;enabled?:boolean;item?:string;action?:()=>void};
class Item {
  id=crypto.randomUUID();
  constructor(public options:Options) {}
  static async new(options:Options) {return new Item(options);}
}
export const MenuItem=Item;
export const PredefinedMenuItem=Item;
export class Menu {
  constructor(private items:Item[]) {}
  static async new({items}:{items:Item[]}) { return new Menu(items); }
  async popup() {
    const id=await invoke<string|null>('menu',{items:this.items.map(i=>({id:i.id,text:i.options.text??'',enabled:i.options.enabled??true,separator:i.options.item==='Separator'}))});
    this.items.find(i=>i.id===id)?.options.action?.();
  }
}
