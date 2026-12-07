// macOS-only offline concept renderer. The iPhone app remains RealityKit.
import Foundation
import AppKit
import SceneKit
import Metal
let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
func color(_ h:Int)->NSColor { NSColor(srgbRed:CGFloat((h>>16)&255)/255,green:CGFloat((h>>8)&255)/255,blue:CGFloat(h&255)/255,alpha:1) }
let canvas=color(0xF5F3ED), road=color(0x65787D), paint=color(0xF7F4E9), blue=color(0x1966DD), orange=color(0xEE952B), ink=color(0x172F39)
func material(_ c:NSColor,rough:CGFloat=0.8)->SCNMaterial { let m=SCNMaterial();m.lightingModel = .physicallyBased;m.diffuse.contents=c;m.roughness.contents=rough;m.metalness.contents=0.05;return m }
@discardableResult func box(_ root:SCNNode,_ w:CGFloat,_ h:CGFloat,_ d:CGFloat,_ x:Float,_ y:Float,_ z:Float,_ c:NSColor,_ radius:CGFloat=0)->SCNNode {
 let g=SCNBox(width:w,height:h,length:d,chamferRadius:radius);g.materials=[material(c)];let n=SCNNode(geometry:g);n.position=SCNVector3(x,y,z);root.addChildNode(n);return n
}
func label(_ text:String,_ c:NSColor)->SCNNode {
 let img=NSImage(size:NSSize(width:96,height:64));img.lockFocus();NSColor.white.setFill();NSBezierPath(roundedRect:NSRect(x:2,y:2,width:92,height:60),xRadius:28,yRadius:28).fill();(text as NSString).draw(in:NSRect(x:2,y:7,width:92,height:50),withAttributes:[.font:NSFont.systemFont(ofSize:text.count > 3 ? 22 : 36,weight:.bold),.foregroundColor:c,.paragraphStyle:{let s=NSMutableParagraphStyle();s.alignment = .center;return s}()]);img.unlockFocus()
 let p=SCNPlane(width:1.6,height:1.05);let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=img;m.isDoubleSided=true;p.materials=[m];let n=SCNNode(geometry:p);n.constraints=[SCNBillboardConstraint()];n.position=SCNVector3(1.1,2.7,0.3);return n
}
func car(_ c:NSColor,_ badge:String)->SCNNode {
 let n=SCNNode();box(n,2.05,0.62,4.5,0,0.76,0,c,0.22);box(n,1.92,0.16,4.15,0,1.05,0,c,0.12)
 let glass=box(n,1.68,0.65,2.55,0,1.45,0.3,color(0x284451),0.24);glass.geometry?.materials=[material(color(0x284451),rough:0.14)]
 box(n,1.48,0.17,1.48,0,1.8,0.44,c,0.13)
 // Slightly reflective hood and rear deck; separate lamps and grille.
 box(n,1.85,0.08,1.13,0,1.13,-1.6,c,0.07);box(n,1.66,0.16,0.08,0,0.61,-2.24,color(0x27343B),0.03)
 for side:Float in [-1,1] {
  box(n,0.39,0.13,0.08,side*0.73,0.91,-2.22,color(0xF3E8BF),0.035).name="frontLamp"
  box(n,0.38,0.13,0.08,side*0.73,0.91,2.23,color(0x9C2833),0.035).name="rearLamp"
  box(n,0.24,0.12,0.30,side*1.03,1.25,-0.57,c,0.05)
  for z:Float in [-1.36,1.40] {
   let tire=SCNCylinder(radius:0.44,height:0.23);tire.materials=[material(color(0x1A2429))];let t=SCNNode(geometry:tire);t.position=SCNVector3(side*1.01,0.48,z);t.eulerAngles.z = .pi/2;n.addChildNode(t)
   let hub=SCNCylinder(radius:0.27,height:0.245);hub.materials=[material(color(0xB5C0C5),rough:0.35)];let h=SCNNode(geometry:hub);h.position=t.position;h.eulerAngles=t.eulerAngles;n.addChildNode(h)
  }
 }
 if !badge.isEmpty {n.addChildNode(label(badge,ink))};return n
}
func scene(_ index:Int)->(SCNScene,SCNRenderer,[String:SCNNode]) {
 let s=SCNScene();s.background.contents=canvas;let r=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil);r.scene=s
 let cam=SCNNode();cam.camera=SCNCamera();cam.camera!.usesOrthographicProjection=true;cam.camera!.orthographicScale=18.2;cam.camera!.zNear=0.1;cam.camera!.zFar=100;cam.position=SCNVector3(0,31,17);cam.look(at:SCNVector3(0,0,0));cam.camera!.wantsHDR=false;cam.camera!.exposureOffset = -0.25;s.rootNode.addChildNode(cam);r.pointOfView=cam
 let sun=SCNNode();sun.light=SCNLight();sun.light!.type = .directional;sun.light!.intensity=1200;sun.light!.castsShadow=true;sun.light!.shadowMode = .deferred;sun.light!.shadowRadius=7;sun.light!.shadowSampleCount=24;sun.light!.shadowColor=NSColor(white:0,alpha:0.20);sun.eulerAngles=SCNVector3(-1.0,-0.5,0);s.rootNode.addChildNode(sun)
 let fill=SCNNode();fill.light=SCNLight();fill.light!.type = .ambient;fill.light!.intensity=480;s.rootNode.addChildNode(fill)
 box(s.rootNode,31,0.55,31,0,-0.32,0,color(0xE3E6DA),0.6)
 var nodes:[String:SCNNode]=[:]
 if index==3 {
  // Macro study of a generic tyre, not a calibrated diagnostic photograph.
  cam.camera!.orthographicScale=8.8;cam.position=SCNVector3(12,14,16);cam.look(at:SCNVector3(0,4.0,0));box(s.rootNode,15,0.4,15,0,-0.28,0,color(0xE4E7DF),0.4)
  let tyre=SCNNode();let cylinder=SCNTube(innerRadius:3.0,outerRadius:4.5,height:3.8);cylinder.materials=[material(color(0x202A30),rough:0.9)];tyre.geometry=cylinder;tyre.eulerAngles.z = .pi/2;tyre.position.y=4.5;s.rootNode.addChildNode(tyre)
  for x:Float in [-1.4,-0.7,0,0.7,1.4] {
   let torus=SCNTorus(ringRadius:4.5,pipeRadius:0.15);torus.materials=[material(color(0x35454D))];let n=SCNNode(geometry:torus);n.eulerAngles.z = .pi/2;n.position=SCNVector3(x,4.5,0);s.rootNode.addChildNode(n)
  }
  // Depth is supplied by the question caption; geometry is not a calibrated measurement.
  let given=label("1,2 мм",ink);given.position=SCNVector3(0,10.4,0);s.rootNode.addChildNode(given)
  return(s,r,nodes)
 }
 box(s.rootNode,10.5,0.08,31,0,0.01,0,road)
 if index==0 {box(s.rootNode,31,0.08,10.5,0,0.03,0,road)}
 if index != 2 && index != 1 {
  for z in stride(from:Float(-14),through:14,by:3.0) {if index != 0 || abs(z)>6 {box(s.rootNode,0.15,0.015,1.35,0,0.065,z,paint,0.025)}}
  if index==0 {for x in stride(from:Float(-14),through:14,by:3.0) {if abs(x)>6 {box(s.rootNode,1.35,0.015,0.15,x,0.075,0,paint,0.025)}}}
 }
 if index==1 {
  // Gate and unlit signal as stated in the question; no invented train.
  box(s.rootNode,1.0,1.8,0.8,-6,0.9,-3,color(0xEDE7D9),0.1)
  let pivot=SCNNode();pivot.position=SCNVector3(-5.7,1.9,-3);s.rootNode.addChildNode(pivot)
  box(pivot,11,0.32,0.33,5.5,0,0,paint,0.08)
  for x in stride(from:Float(0.6),through:10.4,by:1.9) {box(pivot,0.9,0.34,0.35,x,0,0,color(0xC54D41),0.04)}
  pivot.eulerAngles.z=0.8;nodes["gate"]=pivot
  box(s.rootNode,0.12,3.2,0.12,6.0,1.6,-3,color(0x818D8B))
  box(s.rootNode,0.85,1.40,0.26,6.0,3.55,-3,color(0x23343D),0.12)
  for y:Float in [3.25,3.85] { let lens=SCNSphere(radius:0.20);lens.materials=[material(color(0x3B262B))];let light=SCNNode(geometry:lens);light.position=SCNVector3(6,y,-2.83);s.rootNode.addChildNode(light) }
 }
 if index==2 {for x in stride(from:Float(-4.6),through:4.6,by:1.30) {box(s.rootNode,0.70,0.025,3.2,x,0.08,-7,paint,0.03)}}
 let a=car(blue,index==0 ? "А" : "");a.position=SCNVector3(2.55,0,index==0 ? 11 : index==2 ? 5 : 8);s.rootNode.addChildNode(a);nodes["a"]=a
 if index==0 || index==4 {
  let b=car(orange,index==0 ? "Б" : "");b.position=index==0 ? SCNVector3(11,0,-2.55) : SCNVector3(-2.55,0,8);if index==0 {b.eulerAngles.y = .pi/2};s.rootNode.addChildNode(b);nodes["b"]=b
 }
 if index==2 {
  a.position.x=3.8;a.position.z=0.85
  box(s.rootNode,0.07,0.035,4.0,6.4,0.09,-3.4,ink)
  for z:Float in [-5.4,-1.4] {box(s.rootNode,0.6,0.035,0.07,6.4,0.09,z,ink)}
  let measure=label("4 м",ink);measure.position=SCNVector3(7.6,1.1,-3.4);s.rootNode.addChildNode(measure)
  let zone=box(s.rootNode,1.3,0.03,5.0,4.9,0.13,-2.9,color(0xD66C38));zone.opacity=0;nodes["zone"]=zone
  let limit=label("5 м",color(0xAE4826));limit.position=SCNVector3(7.9,1.1,-0.4);limit.opacity=0;s.rootNode.addChildNode(limit);nodes["limit"]=limit
 }
 if index==5 {
  s.background.contents=color(0x15232D);cam.camera!.exposureOffset = -1.6;fill.light!.intensity=180;sun.light!.intensity=260
  box(s.rootNode,31,0.03,31,0,-0.02,0,color(0x27343B),0)
 }
 return(s,r,nodes)
}
func smooth(_ x:Double)->Double {let t=min(1,max(0,x));return t*t*(3-2*t)}
struct Study:Decodable { let title,country,questionID,before,after:String }
struct Studies:Decodable { let scenes:[Study] }
let studies=try JSONDecoder().decode(Studies.self,from:Data(contentsOf:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("content-authoring/visuals/storyboards.json"))).scenes
func compose(_ image:NSImage,_ study:Study,_ after:Bool)->NSImage {
 let art=NSImage(size:NSSize(width:720,height:860));art.lockFocus();canvas.setFill();NSRect(x:0,y:0,width:720,height:860).fill()
 let style=NSMutableParagraphStyle();style.lineBreakMode = .byWordWrapping
 func text(_ value:String,_ rect:NSRect,_ size:CGFloat,_ weight:NSFont.Weight,_ c:NSColor) { (value as NSString).draw(in:rect,withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:c,.paragraphStyle:style]) }
 text("Roadwise · "+study.title,NSRect(x:42,y:794,width:636,height:46),25,.semibold,ink)
 text(study.country+" · "+study.questionID+" · эскиз сцены",NSRect(x:42,y:762,width:636,height:26),15,.regular,color(0x586C73))
 image.draw(in:NSRect(x:60,y:148,width:600,height:600))
 text(after ? "После ответа" : "Условие",NSRect(x:42,y:103,width:636,height:32),21,.semibold,blue)
 text(after ? study.after : study.before,NSRect(x:42,y:23,width:636,height:76),18,.regular,ink)
 art.unlockFocus();return art
}
let fps=24;let only=CommandLine.arguments.count>2 ? Int(CommandLine.arguments[2]) : nil
for index in 0..<6 where only==nil || index==only! {
 let (_,r,nodes)=scene(index);let folder=output.appendingPathComponent("scene-\(index)",isDirectory:true);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
 var staticSnapshot:NSImage?
 for frame in 0..<(fps*6) {
  autoreleasepool {
   let t=max(0,Double(frame)/Double(fps)-1.5)
   SCNTransaction.begin();SCNTransaction.animationDuration=0
   if index==0 {
    let p=smooth(t/1.7);nodes["b"]!.position.x=CGFloat(11-29*p);nodes["b"]!.opacity=CGFloat(min(1,max(0,(15.5-2.25-abs(Double(nodes["b"]!.position.x)))/1.75)))
    let q=smooth((t-1.9)/1.9);nodes["a"]!.position.z=CGFloat(11-29*q);nodes["a"]!.opacity=CGFloat(min(1,max(0,(15.5-2.25-abs(Double(nodes["a"]!.position.z)))/1.75)))
   }
   if index==1 {nodes["gate"]!.eulerAngles.z=CGFloat(0.8*(1-smooth(t/2.4)))}
   if index==2 { nodes["zone"]!.opacity=CGFloat(smooth(t/0.45))*0.28;nodes["limit"]!.opacity=CGFloat(smooth(t/0.45)) }
   if index==4 {
    let p=smooth(t/1.8);nodes["b"]!.position.z=CGFloat(8-26*p);nodes["b"]!.opacity=CGFloat(min(1,max(0,(15.5-2.25-abs(Double(nodes["b"]!.position.z)))/1.75)))
    let q=smooth((t-2.0)/1.8);nodes["a"]!.position.x=CGFloat(2.55-5.1*q);nodes["a"]!.position.z=CGFloat(8-16*q)
   }
   if index==5 {
    let p=CGFloat(smooth(t/1.0));nodes["a"]!.enumerateChildNodes { n,_ in
     if n.name=="frontLamp" || n.name=="rearLamp" {n.geometry?.firstMaterial?.emission.contents=n.name=="rearLamp" ? color(0xE03B38) : color(0xFFF0C7);n.geometry?.firstMaterial?.emission.intensity=p*1.5}
    }
   }
   SCNTransaction.commit()
   let render:NSImage
   if index==3, let cached=staticSnapshot { render=cached }
   else { render=r.snapshot(atTime:Double(frame)/Double(fps),with:CGSize(width:600,height:600),antialiasingMode:.multisampling4X);if index==3 {staticSnapshot=render} }
   let image=compose(render,studies[index],Double(frame)/Double(fps)>=1.5)
   var rect=CGRect(x:0,y:0,width:720,height:860);let cg=image.cgImage(forProposedRect:&rect,context:nil,hints:nil)!;let rep=NSBitmapImageRep(cgImage:cg);let png=rep.representation(using:.png,properties:[:])!
   try! png.write(to:folder.appendingPathComponent(String(format:"%04d.png",frame)))
  }
 }
 print("Rendered scene \(index)")
}
