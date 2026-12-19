// Strict static WebP container and dimension validation. No metadata, animation or unknown chunks.
export function inspectWebP(b: Uint8Array) {
 if (b.length<20||b.length>512000) throw Error("invalid_size");
 const d=new DataView(b.buffer,b.byteOffset,b.byteLength);
 const tag=(i:number)=>String.fromCharCode(...b.subarray(i,i+4));
 if(tag(0)!=="RIFF"||tag(8)!=="WEBP"||d.getUint32(4,true)+8!==b.length) throw Error("invalid_container");
 let w=0,h=0,cw=0,ch=0,frames=0,alpha=false,extended=false;
 for(let i=12;i<b.length;){
   if(i+8>b.length) throw Error("truncated_chunk");
   const t=tag(i), n=d.getUint32(i+4,true), s=i+8, end=s+n, next=end+(n%2);
   if(end>b.length||next>b.length) throw Error("truncated_chunk");
   if(t==="VP8X"){
     if(i!==12||n!==10||extended||b[s]&~0x10||b[s+1]||b[s+2]||b[s+3]) throw Error("metadata_or_animation");
     extended=true; cw=1+b[s+4]+(b[s+5]<<8)+(b[s+6]<<16);ch=1+b[s+7]+(b[s+8]<<8)+(b[s+9]<<16);
   }else if(t==="ALPH"){if(!extended||alpha||frames||n<1)throw Error("invalid_alpha");alpha=true;
   }else if(t==="VP8 "){
     if(++frames!==1||n<10||(b[s]&1)||b[s+3]!==157||b[s+4]!==1||b[s+5]!==42)throw Error("invalid_vp8");
     w=d.getUint16(s+6,true)&16383;h=d.getUint16(s+8,true)&16383;
   }else if(t==="VP8L"){
     if(++frames!==1||n<5||b[s]!==47||alpha)throw Error("invalid_vp8l");
     const bits=d.getUint32(s+1,true);if(bits>>>29)throw Error("invalid_vp8l_version");
     w=(bits&16383)+1;h=((bits>>>14)&16383)+1;
   }else throw Error("metadata_or_unsupported_chunk");
   i=next;
 }
 if(frames!==1||w<1||h<1||w>1200||h>1200||(extended&&(cw!==w||ch!==h)))throw Error("invalid_dimensions");
 return {width:w,height:h,bytes:b.length};
}