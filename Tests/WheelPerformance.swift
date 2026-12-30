import AppKit
import CoreText
import Darwin
import Foundation
import SwiftUI

@main @MainActor struct WheelPerformance {
    struct Fixture {
        let title: String
        let snapshot: ChartSnapshot
        let secondary: ChartSnapshot?
        let comparison: [ChartAspect]
        func wheel() -> ChartWheel {
            ChartWheel(snapshot: snapshot, selectedPlanet: 3, select: { _ in },
                       secondarySnapshot: secondary, comparisonAspects: comparison)
        }
    }
    static func cpu() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec+u.ru_stime.tv_sec)
             + Double(u.ru_utime.tv_usec+u.ru_stime.tv_usec)/1e6
    }
    static func positions(planets: Int, stars: Bool, shifted: Bool) -> [PlanetPosition] {
        let base = (1...planets).map { i in
            PlanetPosition(id:i,longitude:Double((i*29+(shifted ? 13:0))%360),
                           latitude:0,speed:i%3==0 ? -0.7:0.7,house:i%12+1)
        }
        if !stars { return base }
        return base + FixedStarCatalog.ids.sorted().enumerated().map { index,id in
            // Some fixed stars are deliberately near an existing planet;
            // remaining stars exercise densely spaced label placement.
            let degree = index < planets ? base[index].longitude + 0.15 : Double((index*11+7)%360)
            return PlanetPosition(id:id,longitude:degree,latitude:0,speed:0,house:index%12+1,
                                 fixedStarName:"Synthetic \(id)",magnitude:1.0)
        }
    }
    static func aspects(first: [PlanetPosition], second: [PlanetPosition], comparative: Bool) -> [ChartAspect] {
        var result:[ChartAspect]=[]
        for a in first {
            for b in second {
                if !comparative && a.id >= b.id { continue }
                if a.isFixedStar || b.isFixedStar {
                    if a.isFixedStar && b.isFixedStar { continue }
                    let diff=abs(a.longitude-b.longitude), arc=min(diff,360-diff)
                    if arc<1 { result.append(ChartAspect(first:a.id,second:b.id,kind:1,angle:0,orb:arc)) }
                } else if (a.id+b.id)%3 != 0 {
                    let angles:[Double]=[0,180,90,120,60]
                    let kind=(a.id+b.id)%5
                    result.append(ChartAspect(first:a.id,second:b.id,kind:kind+1,angle:angles[kind],orb:0.75))
                }
            }
        }
        return result
    }
    static func snapshot(_ p:[PlanetPosition], aspects:[ChartAspect], shifted:Bool)->ChartSnapshot {
        ChartSnapshot(engine:"synthetic rendering only",julianDay:2451545,
                      positions:p,houseCusps:(0..<12).map {Double($0*30+(shifted ? 13:0))},
                      aspects:aspects,unavailableObjects:[],ascendant:shifted ? 13:0,midheaven:shifted ? 283:270)
    }
    static func fixtures()->[Fixture] {
        let small=positions(planets:12,stars:false,shifted:false)
        let dense=positions(planets:21,stars:true,shifted:false)
        let other=positions(planets:21,stars:true,shifted:true)
        return [
            Fixture(title:"natal-standard",snapshot:snapshot(small,aspects:aspects(first:small,second:small,comparative:false),shifted:false),secondary:nil,comparison:[]),
            Fixture(title:"natal-stars",snapshot:snapshot(dense,aspects:aspects(first:dense,second:dense,comparative:false),shifted:false),secondary:nil,comparison:[]),
            Fixture(title:"comparison-stars",snapshot:snapshot(dense,aspects:[],shifted:false),
                    secondary:snapshot(other,aspects:[],shifted:true),comparison:aspects(first:dense,second:other,comparative:true))
        ]
    }
    static func markerRecords(_ points:[Int:CGPoint])->[[Double]] {
        points.keys.sorted().map { key in
            let value=points[key]!
            return [Double(key),Double(value.x),Double(value.y)]
        }
    }
    static func render(_ folder:URL, root:URL, fixtures:[Fixture]) throws {
        _ = NSApplication.shared
        CTFontManagerRegisterFontsForURL(root.appendingPathComponent("Resources/Fonts/AstraGlassAstrology.ttf") as CFURL,.process,nil)
        for fixture in fixtures {
            let view=fixture.wheel().frame(width:760,height:760).environment(\.colorScheme,.light).background(Color.white)
            let renderer=ImageRenderer(content:view)
            renderer.scale=2
            guard let image=renderer.cgImage, image.width==1520, image.height==1520,
                  let png=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else {
                throw NSError(domain:"WheelPerformance",code:1,userInfo:[NSLocalizedDescriptionKey:"Native synthetic wheel render failed"])
            }
            try png.write(to:folder.appendingPathComponent(fixture.title+".png"))
        }
    }
    static func main() throws {
        let args=CommandLine.arguments
        guard args.count==4 else { fatalError("mode result-or-folder root") }
        let mode=args[1], result=URL(fileURLWithPath:args[2]), root=URL(fileURLWithPath:args[3])
        let fixtures=fixtures()
        if mode=="render" { try render(result,root:root,fixtures:fixtures); return }
        precondition(mode=="lookup" || mode=="frame")
        let radii:[CGFloat]=[240,320,420]
        let center=CGPoint(x:450,y:450)
        var reference:[[String:Any]]=[]
        var prepared:[(Fixture,CGFloat,[Int:CGPoint],[Int:CGPoint])]=[]
        for f in fixtures {
            for r in radii {
                let wheel=f.wheel()
                let (markers,secondary)=wheel.probeMarkers(radius:r,center:center)
                let endpoints=wheel.probeEndpoints(radius:r,center:center,markers:markers,secondaryMarkers:secondary)
                prepared.append((f,r,markers,secondary))
                reference.append(["fixture":f.title,"radius":Double(r),"primary":markerRecords(markers),
                                  "secondary":markerRecords(secondary),"endpoints":endpoints])
            }
        }
        var checksum:Int64=0, endpointVisits=0
        let repeats=mode=="lookup" ? 80:12
        let begin=DispatchTime.now().uptimeNanoseconds, u0=cpu()
        for _ in 0..<repeats {
            for (fixture,r,preparedPrimary,preparedSecondary) in prepared {
                let wheel=fixture.wheel() // includes real production init cost
                let (primary,secondary)=mode=="frame" ? wheel.probeMarkers(radius:r,center:center) : (preparedPrimary,preparedSecondary)
                // The production wheel visits aspect endpoints separately for
                // its paint and accessibility/hit-target paths.
                for _ in 0..<2 {
                    let endpoints=wheel.probeEndpoints(radius:r,center:center,markers:primary,secondaryMarkers:secondary)
                    for row in endpoints {
                        for value in row { checksum &+= Int64(value*1_000_000) }
                        endpointVisits += 1
                    }
                }
            }
        }
        let end=DispatchTime.now().uptimeNanoseconds, u1=cpu()
        let bytes=try JSONSerialization.data(withJSONObject:reference,options:[.sortedKeys])
        try bytes.write(to:result)
        let report:[String:Any]=["wall_s":Double(end-begin)/1e9,"cpu_s":u1-u0,
            "frames":prepared.count*repeats,"endpoint_visits":endpointVisits,"checksum":checksum]
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys])+Data([10]))
    }
}
