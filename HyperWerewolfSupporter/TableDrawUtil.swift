//
//  TableDrawUtil.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/10/23.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import Foundation

enum TableDrawUtil {
    static func seatFrames(positionCount: Int, outerRect: CGRect) -> [CGRect] {
        guard (4...16).contains(positionCount), outerRect.width > 0, outerRect.height > 0 else { return [] }
        let innerTableSize = CGSize(width: outerRect.width / 7, height: outerRect.height / 6)
        var innerTableList: Array<CGRect> = Array(repeating: CGRect.zero, count: positionCount)

        let leftX = outerRect.minX
        let rightX = outerRect.maxX - innerTableSize.width
        
        let overY = outerRect.minY
        let underY = outerRect.maxY - innerTableSize.height
        

        
        let margin3x = outerRect.width / 3
        let x3_1 = leftX + margin3x - innerTableSize.width / 2
        let x3_2 = x3_1 + margin3x
        
        let margin3y = outerRect.height / 3
        let y3_1 = underY - margin3y + innerTableSize.height / 2
        let y3_2 = y3_1 - margin3y
        
        let margin5y = innerTableSize.height * 1.25
        let y5_1 = underY - margin5y
        let y5_2 = y5_1 - margin5y
        let y5_3 = y5_2 - margin5y
        
        let margin6x = innerTableSize.width * 1.2
        let x6_1 = outerRect.minX + margin6x
        let x6_2 = x6_1 + margin6x
        let x6_3 = x6_2 + margin6x
        let x6_4 = x6_3 + margin6x
        
        let centerX = (outerRect.maxX + outerRect.minX - innerTableSize.width) / 2
        let centerY = (outerRect.height) / 2 - (innerTableSize.height / 2) + overY
        
        let initXPosition = outerRect.maxX - ((outerRect.width + innerTableSize.width) / 2)
        let initYPosition = underY
        
        var xPosition = initXPosition
        var yPosition = initYPosition
        
        for pos in 0..<positionCount {
            if (pos == 0) {
                innerTableList[pos] = CGRect.init(
                    x: xPosition, y: yPosition, width: innerTableSize.width, height: innerTableSize.height
                )
                continue
            }
            
            switch positionCount {
            case 4:
                switch pos {
                case 1: xPosition = leftX;          yPosition = centerY; break
                case 2: xPosition = centerX;        yPosition = overY; break
                case 3: xPosition = rightX;         yPosition = centerY; break
                default:break
                }
                break
                
            case 5:
                switch pos {
                case 1: xPosition = leftX;          yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = overY; break
                case 3: xPosition = rightX;         yPosition = overY; break
                case 4: xPosition = rightX;         yPosition = underY; break
                default:break
                }
                break
            case 6:
                switch pos {
                case 1: xPosition = leftX;          yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = overY; break
                case 3: xPosition = centerX;        yPosition = overY; break
                case 4: xPosition = rightX;         yPosition = overY; break
                case 5: xPosition = rightX;         yPosition = underY; break
                default:break
                }
                break
            case 7:
                switch pos {
                case 1: xPosition = leftX;          yPosition = y3_1; break
                case 2: xPosition = leftX;          yPosition = y3_2; break
                case 3: xPosition = x3_1;           yPosition = overY; break
                case 4: xPosition = x3_2;           yPosition = overY; break
                case 5: xPosition = rightX;         yPosition = y3_2; break
                case 6: xPosition = rightX;         yPosition = y3_1; break
                default:break
                }
                break
            case 8:
                switch pos {
                case 1: xPosition = leftX;          yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = centerY; break
                case 3: xPosition = leftX;          yPosition = overY; break
                case 4: xPosition = centerX;        yPosition = overY; break
                case 5: xPosition = rightX;         yPosition = overY; break
                case 6: xPosition = rightX;         yPosition = centerY; break
                case 7: xPosition = rightX;         yPosition = underY; break
                default:break
                }
                break
            case 9:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = y3_1; break
                case 3: xPosition = leftX;          yPosition = y3_2; break
                case 4: xPosition = x3_1;           yPosition = overY; break
                case 5: xPosition = x3_2;           yPosition = overY; break
                case 6: xPosition = rightX;         yPosition = y3_2; break
                case 7: xPosition = rightX;         yPosition = y3_1; break
                case 8: xPosition = x3_2;           yPosition = underY; break
                default:break
                }
                break
            case 10:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = y3_1; break
                case 3: xPosition = leftX;          yPosition = y3_2; break
                case 4: xPosition = x3_1;           yPosition = overY; break
                case 5: xPosition = centerX;        yPosition = overY; break
                case 6: xPosition = x3_2;           yPosition = overY; break
                case 7: xPosition = rightX;         yPosition = y3_2; break
                case 8: xPosition = rightX;         yPosition = y3_1; break
                case 9: xPosition = x3_2;           yPosition = underY; break
                default:break
                }
                break
            case 11:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = underY; break
                case 3: xPosition = leftX;          yPosition = centerY; break
                case 4: xPosition = leftX;          yPosition = overY; break
                case 5: xPosition = x3_1;           yPosition = overY; break
                case 6: xPosition = x3_2;           yPosition = overY; break
                case 7: xPosition = rightX;         yPosition = overY; break
                case 8: xPosition = rightX;         yPosition = centerY; break
                case 9: xPosition = rightX;         yPosition = underY; break
                case 10: xPosition = x3_2;          yPosition = underY; break
                default:break
                }
                break
            case 12:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = underY; break
                case 3: xPosition = leftX;          yPosition = centerY; break
                case 4: xPosition = leftX;          yPosition = overY; break
                case 5: xPosition = x3_1;           yPosition = overY; break
                case 6: xPosition = centerX;        yPosition = overY; break
                case 7: xPosition = x3_2;           yPosition = overY; break
                case 8: xPosition = rightX;         yPosition = overY; break
                case 9: xPosition = rightX;         yPosition = centerY; break
                case 10: xPosition = rightX;        yPosition = underY; break
                case 11: xPosition = x3_2;          yPosition = underY; break
                default:break
                }
                break
            case 13:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = underY; break
                case 3: xPosition = leftX;          yPosition = y3_1; break
                case 4: xPosition = leftX;          yPosition = y3_2; break
                case 5: xPosition = leftX;          yPosition = overY; break
                case 6: xPosition = x3_1;           yPosition = overY; break
                case 7: xPosition = x3_2;           yPosition = overY; break
                case 8: xPosition = rightX;         yPosition = overY; break
                case 9: xPosition = rightX;         yPosition = y3_2; break
                case 10: xPosition = rightX;        yPosition = y3_1; break
                case 11: xPosition = rightX;        yPosition = underY; break
                case 12: xPosition = x3_2;          yPosition = underY; break
                default:break
                }
                break
            case 14:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = underY; break
                case 3: xPosition = leftX;          yPosition = y3_1; break
                case 4: xPosition = leftX;          yPosition = y3_2; break
                case 5: xPosition = leftX;          yPosition = overY; break
                case 6: xPosition = x3_1;           yPosition = overY; break
                case 7: xPosition = centerX;        yPosition = overY; break
                case 8: xPosition = x3_2;           yPosition = overY; break
                case 9: xPosition = rightX;         yPosition = overY; break
                case 10: xPosition = rightX;        yPosition = y3_2; break
                case 11: xPosition = rightX;        yPosition = y3_1; break
                case 12: xPosition = rightX;        yPosition = underY; break
                case 13: xPosition = x3_2;          yPosition = underY; break
                default:break
                }
                break
            case 15:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = underY; break
                case 3: xPosition = leftX;          yPosition = y3_1; break
                case 4: xPosition = leftX;          yPosition = y3_2; break
                case 5: xPosition = leftX;          yPosition = overY; break
                case 6: xPosition = x6_1;           yPosition = overY; break
                case 7: xPosition = x6_2;           yPosition = overY; break
                case 8: xPosition = x6_3;           yPosition = overY; break
                case 9: xPosition = x6_4;           yPosition = overY; break
                case 10: xPosition = rightX;        yPosition = overY; break
                case 11: xPosition = rightX;        yPosition = y3_2; break
                case 12: xPosition = rightX;        yPosition = y3_1; break
                case 13: xPosition = rightX;        yPosition = underY; break
                case 14: xPosition = x3_2;          yPosition = underY; break
                default:break
                }
                break
            case 16:
                switch pos {
                case 1: xPosition = x3_1;           yPosition = underY; break
                case 2: xPosition = leftX;          yPosition = underY; break
                case 3: xPosition = leftX;          yPosition = y5_1; break
                case 4: xPosition = leftX;          yPosition = centerY; break
                case 5: xPosition = leftX;          yPosition = y5_3; break
                case 6: xPosition = leftX;          yPosition = overY; break
                case 7: xPosition = x3_1;           yPosition = overY; break
                case 8: xPosition = centerX;        yPosition = overY; break
                case 9: xPosition = x3_2;           yPosition = overY; break
                case 10: xPosition = rightX;        yPosition = overY; break
                case 11: xPosition = rightX;        yPosition = y5_3; break
                case 12: xPosition = rightX;        yPosition = centerY; break
                case 13: xPosition = rightX;        yPosition = y5_1; break
                case 14: xPosition = rightX;        yPosition = underY; break
                case 15: xPosition = x3_2;          yPosition = underY; break
                default:break
                }
                break
            default:break
                
                
            }
            
            
            
            innerTableList[pos] = CGRect.init(
                x: xPosition, y: yPosition, width: innerTableSize.width, height: innerTableSize.height
            )
        }
        
        
        
        return innerTableList
    }
}
