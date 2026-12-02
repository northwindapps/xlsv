//
//  Datainputview.swift
//  MultiDirectionCollectionView
//
//  Created by 矢野悠人 on 2017/07/03.
//  Copyright © 2017年 Credera. All rights reserved.
//

import UIKit

class Datainputview: UIView {
//    var lastLocation = CGPoint(x: 0, y: 0)
    /*
    // Only override draw() if you perform custom drawing.
    // An empty implementation adversely affects performance during animation.
    override func draw(_ rect: CGRect) {
        // Drawing code
    }
    */

    var view:UIView!

    @IBOutlet weak var okbutton: UIButton!
    
    @IBOutlet weak var stringbox: UITextView!
   
    @IBOutlet weak var copyButton: UIButton!
    
    @IBOutlet weak var handWritingInputButton: UIButton!
    
    @IBOutlet weak var dragbutton: UIButton!
    @IBOutlet weak var returnbutton: UIButton!
    @IBOutlet weak var fontbutton: UIButton!
    
    @IBOutlet weak var rightArrow: UIButton!
    @IBOutlet weak var leftArrow: UIButton!
    @IBOutlet weak var upArrow: UIButton!
    @IBOutlet weak var downArrow: UIButton!
    
    @IBOutlet weak var getValuesButton: UIButton!
    
    @IBOutlet weak var getRefButton: UIButton!
    
    @IBOutlet weak var sinButton: UIButton!
    @IBOutlet weak var asinButton: UIButton!
    @IBOutlet weak var cosButton: UIButton!
    @IBOutlet weak var acosButton: UIButton!
    @IBOutlet weak var tanButton: UIButton!
    @IBOutlet weak var atanButton: UIButton!
    
    @IBOutlet weak var logdButton: UIButton!
    @IBOutlet weak var lnButton: UIButton!
    
    @IBOutlet weak var expButton: UIButton!
    @IBOutlet weak var powButton: UIButton!
    
    @IBOutlet weak var sqrtButton: UIButton!
    @IBOutlet weak var complexButton: UIButton!
    
    @IBOutlet weak var piButton: UIButton!
    @IBOutlet weak var imsumButton: UIButton!
    
    @IBOutlet weak var imsubButton: UIButton!
    @IBOutlet weak var improButton: UIButton!
    
    @IBOutlet weak var imargButton: UIButton!
    @IBOutlet weak var imdivButton: UIButton!
    
    @IBOutlet weak var imabsButton: UIButton!
    @IBOutlet weak var imrectButton: UIButton!
    
    @IBOutlet weak var plusButton: UIButton!
    @IBOutlet weak var crossButton: UIButton!
    
    @IBOutlet weak var openBraceButton: UIButton!
    @IBOutlet weak var closeBraceButton: UIButton!
    
    @IBOutlet weak var commaButton: UIButton!
    @IBOutlet weak var colonButton: UIButton!
    
    @IBOutlet weak var speechButton: UIButton!
    
    
    //new buttons
    
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        // Initialization code SUSPEND
//        let panRecognizer = UIPanGestureRecognizer(target:self, action:#selector(detectPan))
//        self.gestureRecognizers = [panRecognizer]
        setup()
    }
    
    required init(coder aDecoder:NSCoder)
    {
        super.init(coder:aDecoder)!
        setup()
    }
    
    // Undo/redo (cell values) -- added in code, the nibs have no slot for them.
    // Targets are wired by the owning controller's opendatainputview().
    let undoButton = UIButton(type: .system)
    let redoButton = UIButton(type: .system)

    func setup()
    {
        view = loadviewfromNib()
        view.frame = bounds
        //http://stackoverflow.com/questions/30867325/binary-operator-cannot-be-applied-to-two-UIView.AutoresizingMask-operands
        view.autoresizingMask = [UIView.AutoresizingMask.flexibleWidth, UIView.AutoresizingMask.flexibleHeight]
        addSubview(view)
        installUndoRedoButtons()
    }

    private func installUndoRedoButtons() {
        undoButton.setImage(UIImage(systemName: "arrow.uturn.backward"), for: .normal)
        redoButton.setImage(UIImage(systemName: "arrow.uturn.forward"), for: .normal)
        undoButton.tintColor = .white
        redoButton.tintColor = .white
        undoButton.accessibilityLabel = PanelStrings.undo
        redoButton.accessibilityLabel = PanelStrings.redo
        undoButton.isEnabled = false
        redoButton.isEnabled = false

        if UIDevice.current.userInterfaceIdiom == .pad {
            // Empty stretch of the top formula-button row, between PI and ◉.
            undoButton.frame = CGRect(x: 410, y: 2, width: 50, height: 30)
            redoButton.frame = CGRect(x: 468, y: 2, width: 50, height: 30)
        } else {
            // The phone bar is full: narrow the text box and stack the two
            // buttons in the strip that frees up.
            if let box = stringbox {
                box.frame.size.width -= 34
                undoButton.frame = CGRect(x: box.frame.maxX + 2, y: 1, width: 30, height: 28)
                redoButton.frame = CGRect(x: box.frame.maxX + 2, y: 31, width: 30, height: 28)
            }
        }
        view.addSubview(undoButton)
        view.addSubview(redoButton)
    }
    
//    @objc func detectPan(_ recognizer:UIPanGestureRecognizer) {
//         let translation  = recognizer.translation(in: self.superview)
//         self.center = CGPoint(x: lastLocation.x + translation.x, y: lastLocation.y + translation.y)
//     }
//
//    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
//        // Promote the touched view
//        self.superview?.bringSubview(toFront: self)
//
//        // Remember original location
//        lastLocation = self.center
//    }
    
    //http://stackoverflow.com/questions/34658838/instantiate-view-from-nib-throws-error
    func loadviewfromNib() ->UIView
    {
       
        
        switch UIDevice.current.userInterfaceIdiom {
        case .phone:
            // It's an iPhone
            let bundle = Bundle(for: type(of: self))
            let nib = UINib(nibName: "Datainput",bundle: bundle)
            let view = nib.instantiate(withOwner: self, options: nil)[0] as! UIView
            return view
        case .pad:
            // It's an iPad
            let bundle = Bundle(for: type(of: self))
            let nib = UINib(nibName: "Input4Pad",bundle: bundle)
            let view = nib.instantiate(withOwner: self, options: nil)[0] as! UIView
            return view
        default:
            let bundle = Bundle(for: type(of: self))
            let nib = UINib(nibName: "Datainput",bundle: bundle)
            let view = nib.instantiate(withOwner: self, options: nil)[0] as! UIView
            return view
        }
        
        
    }
    
}

extension Datainputview {
    // Where the input bar goes: directly above the on-screen keyboard when the
    // keyboard overlaps `container`, otherwise at the bottom of the container's
    // safe area. The old placement used only the last keyboard *height* and a
    // hard-coded y = 200 fallback, so with no on-screen keyboard (e.g. an
    // iPhone with a hardware keyboard) the bar landed mid-grid on top of the
    // cell being edited, and it never moved when the keyboard changed height.
    static func placementFrame(size: CGSize, x: CGFloat, keyboardFrameInScreen: CGRect?, in container: UIView) -> CGRect {
        var bottom = container.bounds.maxY - container.safeAreaInsets.bottom
        if let keyboard = keyboardFrameInScreen, keyboard.height > 0, let window = container.window {
            let keyboardInContainer = container.convert(keyboard, from: window.screen.coordinateSpace)
            if keyboardInContainer.minY < container.bounds.maxY {
                bottom = min(bottom, keyboardInContainer.minY)
            }
        }
        let y = max(container.safeAreaInsets.top, bottom - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
